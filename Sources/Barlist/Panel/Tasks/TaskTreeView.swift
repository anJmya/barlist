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
final class TreeRowView: NSTableRowView {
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
final class TreeCellView: NSHostingView<AnyView> {
    var menuProvider: (() -> NSMenu?)?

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
    private var lastHeights: (TreeItem?, Bool) = (nil, false)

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
        let heights = (controller.editing, controller.renameIsEmpty)
        if heights.0 != lastHeights.0 || heights.1 != lastHeights.1 {
            lastHeights = heights
            outline.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<outline.numberOfRows))
        }
        syncSelection(in: outline)
        outline.sizeLastColumnToFit()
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
        TreeRowView()
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let item = self.item(item) else { return nil }
        let cell = TreeCellView(rootView: AnyView(TreeRowContent(controller: controller, item: item).themed()))
        cell.sizingOptions = []
        cell.menuProvider = { [weak self] in
            guard let self, let outline = self.outline else { return nil }
            return self.menu(forRow: outline.row(forItem: self.nodes[item]))
        }
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        let item = self.item(item)
        return item != nil && item == controller.editing && controller.renameIsEmpty ? TaskRow.heightWithMessage : TaskRow.height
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

    @objc func doubleClicked(_ sender: NSOutlineView) {
        guard let item = item(sender.item(atRow: sender.clickedRow)), item != .inbox else { return }
        controller.beginRename(item)
    }

    // MARK: Context menu (S-012)

    func menu(forRow row: Int) -> NSMenu? {
        guard let outline else { return nil }
        let item = row >= 0 ? self.item(outline.item(atRow: row)) : nil
        if let item, item != controller.selection { controller.select(item) }
        return TreeMenu.make(for: item, controller: controller)
    }
}

/// The context menu of a row. A project offers «Новый подпроект»,
/// «Переименовать» and «Удалить»; a task «Переименовать» and «Удалить»,
/// then «Новый проект»; «Входящие» and the empty space under the rows
/// «Новый проект». Right-click selects the row first, so the shortcuts
/// shown (⇧⌘N, Return, ⌘⌫) are true for it.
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
            menu.addItem(.separator())
            menu.addItem(FooterMenu.deleteItem {
                controller.select(.project(uid))
                controller.deleteSelected()
            })
        case .task(let uid):
            menu.addItem(FooterMenu.renameItem { controller.beginRename(.task(uid)) })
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
