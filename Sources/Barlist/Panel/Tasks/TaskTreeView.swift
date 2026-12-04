import AppKit
import BarlistKit
import SwiftUI

/// The Tasks tree (S-010): an NSOutlineView, as BRIEF decides, with the
/// SwiftUI rows inside its cells. The controller owns the data, selection
/// and expansion; this view mirrors them and reports clicks on triangles
/// and rows back. Keys never reach the outline: the panel sends them to
/// `TaskListController.handleListKey`, so the keyboard works the same
/// whether the mouse or the keyboard was used last.
struct TaskTreeView: View {
    let controller: TaskListController

    var body: some View {
        // Reading these here makes SwiftUI call updateNSView when they change.
        OutlineRepresentable(controller: controller, version: controller.version, selection: controller.selection,
                             editing: controller.editing, renameIsEmpty: controller.renameIsEmpty)
    }
}

private struct OutlineRepresentable: NSViewRepresentable {
    let controller: TaskListController
    let version: Int
    let selection: TreeItem?
    let editing: TreeItem?
    let renameIsEmpty: Bool

    func makeCoordinator() -> TreeOutlineCoordinator { TreeOutlineCoordinator(controller: controller) }


    func makeNSView(context: Context) -> NSScrollView {
        let outline = TreeOutlineView()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("tree"))
        column.resizingMask = .autoresizingMask
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.style = .plain
        outline.indentationPerLevel = TreeOutlineView.indent
        outline.indentationMarkerFollowsCell = true
        outline.rowHeight = TaskRow.height
        outline.intercellSpacing = .zero
        outline.backgroundColor = .clear
        outline.usesAlternatingRowBackgroundColors = false
        outline.gridStyleMask = []
        outline.focusRingType = .none
        // Keys go through the panel (BarlistPanel.listKeyHandler), never to the outline.
        outline.refusesFirstResponder = true
        outline.allowsEmptySelection = true
        outline.allowsMultipleSelection = false
        outline.autoresizesOutlineColumn = false
        outline.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        outline.setAccessibilityLabel("Задачи")

        let coordinator = context.coordinator
        outline.dataSource = coordinator
        outline.delegate = coordinator
        outline.target = coordinator
        outline.doubleAction = #selector(TreeOutlineCoordinator.doubleClicked(_:))
        outline.menuProvider = { [weak coordinator] row in coordinator?.menu(forRow: row) }
        // S-050: rows drag inside the tree only, as a move.
        outline.registerForDraggedTypes([TreeOutlineCoordinator.rowType])
        outline.setDraggingSourceOperationMask(.move, forLocal: true)
        outline.setDraggingSourceOperationMask([], forLocal: false)
        outline.draggingDestinationFeedbackStyle = .regular
        coordinator.outline = outline

        let scroll = NSScrollView()
        scroll.documentView = outline
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.horizontalScrollElasticity = .none
        coordinator.sync()
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.controller = controller
        context.coordinator.sync()
    }
}

/// The outline with Finder's 16 pt indent, the Barlist selection, and a
/// context menu per row.
final class TreeOutlineView: NSOutlineView {
    static let indent: CGFloat = 16
    /// Moves the triangles and rows right, so the first triangle lines up
    /// with the panel's 16 pt margin and sits inside the selection.
    static let leadingInset: CGFloat = Space.md
    var menuProvider: ((Int) -> NSMenu?)?
    /// The width changed: wrapped titles need new row heights (S-053).
    var onWidthChange: (() -> Void)?

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize.width != frame.width
        super.setFrameSize(newSize)
        if changed { onWidthChange?() }
    }

    override func frameOfOutlineCell(atRow row: Int) -> NSRect {
        var frame = super.frameOfOutlineCell(atRow: row)
        frame.origin.x += Self.leadingInset
        return frame
    }

    override func frameOfCell(atColumn column: Int, row: Int) -> NSRect {
        var frame = super.frameOfCell(atColumn: column, row: row)
        frame.origin.x += Self.leadingInset
        frame.size.width -= Self.leadingInset
        return frame
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        return menuProvider?(row)
    }
}

/// Draws the selection as the panel always has: an accent fill with
/// rounded corners, inset from the panel's edges. Always emphasized, so the
/// triangle turns white on it even though the outline never takes focus.
/// Hover help: the whole title over a cut title (S-053), the full date over
/// the due date (S-061). The cells let the mouse through (S-050), so the row has them.
final class TreeRowView: NSTableRowView, NSViewToolTipOwner {
    /// The whole title, only when the row cuts it.
    var titleTip: String? { didSet { if titleTip != oldValue { updateTips() } } }
    /// «Срок: 20 декабря 2026» over the due date, and how wide the date is.
    var dueTip: (text: String, width: CGFloat)? {
        didSet { if dueTip?.text != oldValue?.text || dueTip?.width != oldValue?.width { updateTips() } }
    }
    private var dueTag: NSView.ToolTipTag?

    /// The due date's rect: at the right, inside the cell's trailing padding.
    var dueRect: NSRect? {
        dueTip.map { NSRect(x: bounds.maxX - Space.lg - $0.width - Space.xs, y: 0, width: $0.width + 2 * Space.xs, height: bounds.height) }
    }

    /// What hovering at `point` shows; nil: nothing.
    func tip(at point: NSPoint) -> String? {
        if let dueTip, let dueRect, dueRect.contains(point) { return dueTip.text }
        return titleTip
    }

    private func updateTips() {
        removeAllToolTips()
        dueTag = nil
        let due = dueRect
        if titleTip != nil {
            addToolTip(due.map { NSRect(x: 0, y: 0, width: $0.minX, height: bounds.height) } ?? bounds, owner: self, userData: nil)
        }
        if let due { dueTag = addToolTip(due, owner: self, userData: nil) }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed { updateTips() }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        (tag == dueTag ? dueTip?.text : titleTip) ?? ""
    }

    override var isEmphasized: Bool {
        get { true }
        set {}
    }

    override func drawSelection(in dirtyRect: NSRect) {
        NSColor(Palette.accent).setFill()
        let rect = bounds.insetBy(dx: Space.sm, dy: 0)
        NSBezierPath(roundedRect: rect, xRadius: Radius.row, yRadius: Radius.row).fill()
    }
}

/// A row's SwiftUI content, with the row's context menu on right-click.
/// Clicks go to the outline, which selects, renames on a double-click and
/// starts a drag (S-050); only the circle of a task, a phone number in its
/// title (S-062) and an open rename field take the mouse themselves.
final class TreeCellView: NSHostingView<AnyView> {
    var menuProvider: (() -> NSMenu?)?
    /// A task's row: the circle at the leading edge takes clicks.
    var hasCircle = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        if hit !== self { return hit }  // an AppKit view inside: the rename field, a phone number in the title (S-062)
        let local = convert(point, from: superview)
        let circle = Space.xs + TaskRow.iconWidth + Space.xs
        return hasCircle && local.x <= circle ? self : nil
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?() ?? super.menu(for: event)
    }
}

/// Identity for NSOutlineView, which keeps items by object. One per row, reused across reloads.
final class TreeNode: NSObject {
    let item: TreeItem
    init(_ item: TreeItem) { self.item = item }
}

final class TreeOutlineCoordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
    var controller: TaskListController
    weak var outline: NSOutlineView?
    /// The children the outline was last told about.
    private var known: [TreeItem?: [TreeItem]] = [:]
    private var nodes: [TreeItem: TreeNode] = [:]
    /// True while this coordinator changes the outline, so its delegate calls are not user actions.
    private var syncing = false
    private var collapsing = false
    /// What the row heights were last measured for (S-053).
    private var measured: HeightKey?
    /// The cell width of a row at level 0; deeper rows are 16 pt narrower per level.
    private var cellWidth: CGFloat = 0

    private struct HeightKey: Equatable {
        let width: CGFloat
        let selection: TreeItem?
        let editing: TreeItem?
        let renameIsEmpty: Bool
        let version: Int
    }

    init(controller: TaskListController) {
        self.controller = controller
    }

    private func node(_ item: TreeItem) -> TreeNode {
        if let node = nodes[item] { return node }
        let node = TreeNode(item)
        nodes[item] = node
        return node
    }

    private func item(_ object: Any?) -> TreeItem? { (object as? TreeNode)?.item }

    // MARK: Sync from the controller

    func sync() {
        guard let outline else { return }
        // Later: row heights report truncation while the outline lays out its rows.
        controller.onTruncationChange = { [weak self] item in DispatchQueue.main.async { self?.updateToolTip(item) } }
        controller.onRowHeightChange = { [weak self] item in self?.remeasure([item]) }
        (outline as? TreeOutlineView)?.onWidthChange = { [weak self] in self?.remeasureAll() }
        syncing = true
        defer { syncing = false }
        let tree = controller.tree
        let new = tree.children
        // Row animations park cells in a temporary clip view; a name field in
        // one would lose focus and end the edit. No animation while editing.
        let animate = controller.editing == nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.beginGrouping()
        if !animate { NSAnimationContext.current.duration = 0 }
        if known.isEmpty {
            known = new
            outline.reloadData()
        } else if new != known {
            apply(from: known, to: new, in: outline, animate: animate)
        }
        syncExpansion(tree.children(of: nil), in: outline)
        NSAnimationContext.endGrouping()
        outline.sizeLastColumnToFit()
        remeasureAll()
        syncSelection(in: outline)
        for row in 0..<outline.numberOfRows { if let item = item(outline.item(atRow: row)) { updateToolTip(item) } }
    }

    // MARK: Row heights (S-053)

    /// Measures every row again when the width, the selection, the edited
    /// row or the tree changed. No animation: ↑↓ move row by row at once.
    func remeasureAll() {
        guard let outline else { return }
        if outline.numberOfRows > 0, let first = item(outline.item(atRow: 0)) {
            cellWidth = outline.frameOfCell(atColumn: 0, row: 0).width + CGFloat(controller.tree.level(of: first)) * outline.indentationPerLevel
        }
        let key = HeightKey(width: cellWidth, selection: controller.selection, editing: controller.editing,
                            renameIsEmpty: controller.renameIsEmpty, version: controller.version)
        guard key != measured else { return }
        measured = key
        noteHeights(IndexSet(integersIn: 0..<outline.numberOfRows))
    }

    func remeasure(_ items: [TreeItem]) {
        guard let outline else { return }
        let rows = items.compactMap { nodes[$0] }.map { outline.row(forItem: $0) }.filter { $0 >= 0 }
        noteHeights(IndexSet(rows))
    }

    private func noteHeights(_ rows: IndexSet) {
        guard let outline, !rows.isEmpty else { return }
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        outline.noteHeightOfRows(withIndexesChanged: rows)
        NSAnimationContext.endGrouping()
    }

    /// A task's height for its title at its level: 2 lines at most, all of
    /// it when selected or renamed. Also notes whether the title is cut,
    /// for the tooltip.
    private func taskHeight(_ item: TreeItem, title: String) -> CGFloat {
        guard cellWidth > 0 else { return TaskRow.height }
        let width = TitleMetrics.titleWidth(cellWidth: cellWidth - CGFloat(controller.tree.level(of: item)) * TreeOutlineView.indent,
                                            due: controller.dueText(item))
        let isEditing = controller.editing == item
        let text = isEditing ? controller.renameText : title
        let whole = TitleMetrics.rowHeight(text, width: width, maxLines: nil)
        if isEditing || controller.selection == item {
            controller.setTruncated(item, false)
            return whole
        }
        let shown = TitleMetrics.rowHeight(text, width: width, maxLines: TitleMetrics.collapsedLines)
        controller.setTruncated(item, whole > shown)
        return shown
    }

    /// Row-level changes, so a row being renamed keeps its field and
    /// rows join and leave with a fade.
    private func apply(from old: [TreeItem?: [TreeItem]], to new: [TreeItem?: [TreeItem]], in outline: NSOutlineView, animate: Bool) {
        // Diff the lists the outline has loaded: the root and open containers that still exist.
        var parents: [TreeItem?] = [nil]
        func collect(_ items: [TreeItem]) {
            for item in items where item.isContainer && outline.isItemExpanded(nodes[item]) {
                if new[item] != nil { parents.append(item) }
                collect(old[item] ?? [])
            }
        }
        collect(old[nil] ?? [])
        let diffs = parents.map { parent in (parent, (new[parent] ?? []).difference(from: old[parent] ?? [])) }
        // An item that moves would be removed and inserted in one pass; reload instead.
        let removed = Set(diffs.flatMap { $0.1.removals.map(\.element) })
        let inserted = Set(diffs.flatMap { $0.1.insertions.map(\.element) })
        known = new
        guard removed.isDisjoint(with: inserted) else {
            outline.reloadData()
            return
        }
        let fade: NSTableView.AnimationOptions = animate ? .effectFade : []
        outline.beginUpdates()
        for (parent, diff) in diffs where !diff.isEmpty {
            let parentNode = parent.map(node)
            let removals = diff.removals.map(\.offset).sorted(by: >)
            for offset in removals { outline.removeItems(at: IndexSet(integer: offset), inParent: parentNode, withAnimation: fade) }
            for change in diff.insertions {
                outline.insertItems(at: IndexSet(integer: change.offset), inParent: parentNode, withAnimation: fade)
            }
        }
        outline.endUpdates()
        // Closed containers reload their children when they open.
        for (parent, list) in new {
            guard let parent, old[parent] != list, !parents.contains(parent), let node = nodes[parent],
                  outline.row(forItem: node) >= 0 else { continue }
            outline.reloadItem(node, reloadChildren: true)
        }
        for item in removed where new[item] == nil && !new.values.contains(where: { $0.contains(item) }) {
            nodes[item] = nil
        }
    }

    private func syncExpansion(_ items: [TreeItem], in outline: NSOutlineView) {
        for item in items where item.isContainer {
            let node = node(item)
            let wanted = controller.isExpanded(item)
            if wanted != outline.isItemExpanded(node) {
                if wanted { outline.expandItem(node) } else { outline.collapseItem(node) }
            }
            if wanted { syncExpansion(controller.tree.children(of: item), in: outline) }
        }
    }

    private func syncSelection(in outline: NSOutlineView) {
        let row = controller.selection.flatMap { nodes[$0] }.map { outline.row(forItem: $0) } ?? -1
        // A row being renamed shows its field on the plain background, as in Finder.
        let highlighted = controller.editing == nil || controller.editing != controller.selection
        if row >= 0 {
            if !highlighted {
                if outline.selectedRow >= 0 { outline.deselectAll(nil) }
            } else if outline.selectedRow != row {
                outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            }
            outline.scrollRowToVisible(row)
        } else if outline.selectedRow >= 0 {
            outline.deselectAll(nil)
        }
    }

    // MARK: Data source

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        known[self.item(item)]?.count ?? 0
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        node(known[self.item(item)]?[index] ?? .inbox)
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        self.item(item)?.isContainer ?? false
    }

    // MARK: Delegate

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        let row = TreeRowView()
        if let item = self.item(item) { setTips(of: row, for: item) }
        return row
    }

    /// The whole title, only for a row whose title is cut; the full due date over the date.
    private func setTips(of row: TreeRowView, for item: TreeItem) {
        row.titleTip = controller.truncated.contains(item) ? controller.title(of: item) : nil
        if let text = controller.dueText(item), case .task(let uid) = item, let task = controller.tree.task(uid),
           let label = controller.dueLabel(task) {
            row.dueTip = (label.help, TitleMetrics.dueWidth(text))
        } else {
            row.dueTip = nil
        }
    }

    func updateToolTip(_ item: TreeItem) {
        guard let outline, let node = nodes[item] else { return }
        let row = outline.row(forItem: node)
        guard row >= 0, let view = outline.rowView(atRow: row, makeIfNecessary: false) as? TreeRowView else { return }
        setTips(of: view, for: item)
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let item = self.item(item) else { return nil }
        let cell = TreeCellView(rootView: AnyView(TreeRowContent(controller: controller, item: item).themed()))
        cell.sizingOptions = []
        cell.hasCircle = item.isTask
        cell.menuProvider = { [weak self] in
            guard let self, let outline = self.outline else { return nil }
            return self.menu(forRow: outline.row(forItem: self.nodes[item]))
        }
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        guard let item = self.item(item) else { return TaskRow.height }
        var height = TaskRow.height
        if case .task(let uid) = item, let task = controller.tree.task(uid) {
            height = taskHeight(item, title: task.title)
        }
        if item == controller.editing && controller.renameIsEmpty {
            height += TaskRow.heightWithMessage - TaskRow.height
        }
        return height
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !syncing, !collapsing, let outline else { return }
        let row = outline.selectedRow
        let picked = row >= 0 ? item(outline.item(atRow: row)) : nil
        if picked != controller.selection { controller.select(picked) }
    }

    func outlineViewItemWillCollapse(_ notification: Notification) {
        collapsing = true
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        collapsing = false
        userToggled(notification, expanded: false)
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        userToggled(notification, expanded: true)
    }

    /// A click on a triangle; with Option the whole subtree follows (S-014).
    private func userToggled(_ notification: Notification, expanded: Bool) {
        guard !syncing, let item = item(notification.userInfo?["NSObject"]) else { return }
        let subtree = NSApp.currentEvent?.modifierFlags.contains(.option) ?? false
        if controller.isExpanded(item) != expanded || subtree {
            controller.setExpanded(item, expanded, subtree: subtree)
        }
    }

    /// A task or project opens its title for renaming (S-005, S-015);
    /// «Входящие», which has no name to change, opens or closes.
    @objc func doubleClicked(_ sender: NSOutlineView) {
        guard let item = item(sender.item(atRow: sender.clickedRow)) else { return }
        if item == .inbox {
            controller.setExpanded(item, !controller.isExpanded(item))
        } else {
            controller.beginRename(item)
        }
    }

    // MARK: Drag and drop (S-050)

    static let rowType = NSPasteboard.PasteboardType("com.anton.barlist.row")
    /// The row being dragged now.
    private(set) var dragged: TreeItem?
    /// The closed project the pointer rests on, and when it opens.
    private var hovered: TreeItem?
    private var hoverTimer: Timer?
    /// How long the pointer rests on a closed project before it opens, as in Finder.
    static let springDelay: TimeInterval = 0.7

    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        guard let item = self.item(item), controller.editing == nil, controller.canDrag(item) else { return nil }
        let board = NSPasteboardItem()
        board.setString(item.description, forType: Self.rowType)
        return board
    }

    func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession,
                     willBeginAt screenPoint: NSPoint, forItems draggedItems: [Any]) {
        beginDrag(draggedItems.first.flatMap(item))
    }

    func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession,
                     endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        endDrag()
    }

    /// The panel stays open while a row is dragged.
    func beginDrag(_ item: TreeItem?) {
        dragged = item
        (outline?.window as? BarlistPanel)?.isDraggingRow = item != nil
        if let item { controller.select(item) }
    }

    func endDrag() {
        dragged = nil
        hover(nil)
        guard let panel = outline?.window as? BarlistPanel else { return }
        panel.isDraggingRow = false
        // Dropped outside the panel: it is still Barlist's, so it keeps the keyboard.
        if panel.isVisible, !panel.isKeyWindow { panel.makeKey() }
    }

    func outlineView(_ outlineView: NSOutlineView, validateDrop info: any NSDraggingInfo,
                     proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        guard info.draggingSource as? NSOutlineView === outlineView else { return [] }
        let location = outlineView.convert(info.draggingLocation, from: nil)
        guard let target = proposal(item: self.item(item), index: index, location: location) else {
            hover(nil)
            return []
        }
        outlineView.setDropItem(target.row.map(node), dropChildIndex: target.childIndex ?? NSOutlineViewDropOnItemIndex)
        return .move
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: any NSDraggingInfo,
                     item: Any?, childIndex index: Int) -> Bool {
        let location = outlineView.convert(info.draggingLocation, from: nil)
        return performDrop(item: self.item(item), index: index, location: location)
    }

    /// Where the dragged row would land for what the outline proposes; on a
    /// task the line goes above or below it, by the pointer's half of the row.
    /// A closed project the pointer rests on opens after `springDelay`.
    func proposal(item proposed: TreeItem?, index: Int, location: NSPoint?) -> DropTarget? {
        guard let dragged, let outline else { return nil }
        var proposed = proposed, index = index
        if index < 0, let onTask = proposed, onTask.isTask {
            let row = outline.row(forItem: nodes[onTask])
            let parent = controller.tree.parent(of: onTask)
            guard row >= 0, let parent, let offset = controller.tree.children(of: parent).firstIndex(of: onTask) else { return nil }
            let below = location.map { $0.y > outline.rect(ofRow: row).midY } ?? true
            proposed = parent
            index = offset + (below ? 1 : 0)
        }
        let target = controller.dropTarget(for: dragged, proposed: proposed, childIndex: index)
        hover(target?.childIndex == nil ? target?.row : nil)
        return target
    }

    @discardableResult
    func performDrop(item proposed: TreeItem?, index: Int, location: NSPoint?) -> Bool {
        guard let dragged, let target = proposal(item: proposed, index: index, location: location) else { return false }
        hover(nil)
        return controller.drop(dragged, at: target)
    }

    private func hover(_ item: TreeItem?) {
        guard item != hovered else { return }
        hovered = item
        hoverTimer?.invalidate()
        hoverTimer = nil
        guard let item, item.isContainer, !controller.isExpanded(item) else { return }
        let timer = Timer(timeInterval: Self.springDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.hovered == item, self.dragged != nil else { return }
                self.controller.expandForDrop(item)
            }
        }
        // Common modes: the drag runs its own event loop.
        RunLoop.main.add(timer, forMode: .common)
        hoverTimer = timer
    }

    /// A project stays open under the pointer during a drag.
    func outlineView(_ outlineView: NSOutlineView, shouldCollapseItem item: Any) -> Bool {
        dragged == nil || syncing
    }

    // MARK: Context menu (S-012)

    func menu(forRow row: Int) -> NSMenu? {
        guard let outline else { return nil }
        let item = row >= 0 ? self.item(outline.item(atRow: row)) : nil
        if let item, item != controller.selection { controller.select(item) }
        return TreeMenu.make(for: item, controller: controller)
    }
}

/// The context menu of a row (S-012, S-051), every item with its shortcut.
/// A task: «Переименовать», «Выполнить» (or «Вернуть в работу»),
/// «Переместить в», «Убрать срок» (with a due date, S-060), «Скопировать
/// номер» (with a phone number, S-062), «Удалить», then «Новый проект». A project: «Новый
/// подпроект», «Переименовать», «Переместить в», «Удалить». «Входящие» and
/// the empty space under the rows: «Новый проект». Right-click selects the
/// row first, so the shortcuts shown (Return, Space, ⇧⌘N, ⌘⌫) are true for it.
enum TreeMenu {
    static func make(for item: TreeItem?, controller: TaskListController) -> NSMenu {
        let menu = NSMenu(title: "Задачи")
        menu.autoenablesItems = false
        switch item {
        case .project(let uid):
            menu.addItem(FooterMenu.item("Новый подпроект", key: "n", modifiers: [.command, .shift]) {
                controller.newSubproject(in: uid)
            })
            menu.addItem(FooterMenu.renameItem { controller.beginRename(.project(uid)) })
            menu.addItem(FooterMenu.moveToItem(for: .project(uid), controller: controller))
            menu.addItem(.separator())
            menu.addItem(FooterMenu.deleteItem {
                controller.select(.project(uid))
                controller.deleteSelected()
            })
        case .task(let uid):
            menu.addItem(FooterMenu.renameItem { controller.beginRename(.task(uid)) })
            let isDone = controller.tree.task(uid)?.completedAt != nil
            menu.addItem(FooterMenu.item(isDone ? "Вернуть в работу" : "Выполнить", key: " ", modifiers: []) {
                controller.toggleComplete(uid)
            })
            menu.addItem(FooterMenu.moveToItem(for: .task(uid), controller: controller))
            // S-060: only for a task with a due date.
            if controller.tree.task(uid)?.dueDate != nil {
                menu.addItem(FooterMenu.clearDueItem { controller.clearDueDate(uid) })
            }
            // S-062: only for a task with a phone number.
            if let title = controller.tree.task(uid)?.title,
               let copy = FooterMenu.copyPhoneItem(PhoneNumbers.find(in: title), controller: controller) {
                menu.addItem(copy)
            }
            menu.addItem(.separator())
            menu.addItem(FooterMenu.deleteItem {
                controller.select(.task(uid))
                controller.deleteSelected()
            })
            menu.addItem(.separator())
            menu.addItem(FooterMenu.item("Новый проект", key: "n", modifiers: [.command, .shift]) {
                controller.newSubproject(in: nil)
            })
        case .inbox, nil:
            menu.addItem(FooterMenu.item("Новый проект", key: "n", modifiers: [.command, .shift]) {
                controller.newSubproject(in: nil)
            })
        }
        return menu
    }
}

private extension CollectionDifference.Change {
    var offset: Int {
        switch self {
        case .insert(let offset, _, _), .remove(let offset, _, _): offset
        }
    }

    var element: ChangeElement {
        switch self {
        case .insert(_, let element, _), .remove(_, let element, _): element
        }
    }
}
