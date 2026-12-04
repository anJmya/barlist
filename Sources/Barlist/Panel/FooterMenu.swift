import AppKit
import BarlistKit
import SwiftUI

/// The "…" menu in the panel's footer (S-008, S-011): every panel action that has
/// no button of its own, with its shortcut. An AppKit menu, built fresh on
/// each click, so titles like «Отменить удаление» and the enabled state are
/// always current, and the self-test can read the real items.
enum FooterMenu {
    static let label = "Ещё действия"

    static func make(for controller: TaskListController) -> NSMenu {
        if controller.page == .history { return makeForHistory(controller) }
        let menu = NSMenu(title: label)
        menu.autoenablesItems = false
        let undo = controller.undoManager
        menu.addItem(item("Новый проект", key: "n", modifiers: [.command, .shift]) { controller.newProjectCommand() })
        menu.addItem(item("Найти…", key: "f") { controller.beginSearch() })
        // S-043: only in «Никогда», where done tasks stay in the list.
        if controller.completedMode == .never {
            menu.addItem(item("Убрать выполненные", key: "k", enabled: controller.canClearDone) { controller.clearDone() })
        }
        menu.addItem(.separator())
        // The selected row (S-005, S-006, S-015 to S-018).
        let hasRow = controller.canDeleteSelected
        menu.addItem(renameItem(enabled: hasRow) { controller.beginRename() })
        menu.addItem(deleteItem(enabled: hasRow) { controller.deleteSelected() })
        for (title, key, direction) in moves {
            menu.addItem(item(title, key: key, enabled: controller.canMoveSelected(direction)) { controller.moveSelected(direction) })
        }
        menu.addItem(moveToItem(for: controller.selection, controller: controller))
        // S-060: the selected task's due date.
        menu.addItem(clearDueItem(enabled: controller.selectedDueDate != nil) { controller.clearDueDate() })
        // S-062: only when the selected task has a phone number.
        if let copy = copyPhoneItem(controller.selectedPhones, controller: controller) { menu.addItem(copy) }
        menu.addItem(.separator())
        menu.addItem(item(undo.undoMenuItemTitle, key: "z", enabled: undo.canUndo) { controller.undo() })
        menu.addItem(item(undo.redoMenuItemTitle, key: "z", modifiers: [.command, .shift], enabled: undo.canRedo) { controller.redo() })
        menu.addItem(.separator())
        menu.addItem(item("Сочетания клавиш", key: "/") { controller.toggleShortcuts() })
        menu.addItem(item("Настройки…", key: ",", enabled: controller.openSettings != nil) { controller.showSettings() })
        menu.addItem(.separator())
        menu.addItem(item("Завершить Barlist", key: "q") { controller.quit() })
        return menu
    }

    /// The menu on the History page (S-020 to S-024).
    static func makeForHistory(_ controller: TaskListController) -> NSMenu {
        let menu = NSMenu(title: label)
        menu.autoenablesItems = false
        let undo = controller.undoManager
        menu.addItem(restoreItem(enabled: controller.canRestoreSelected) { controller.restoreSelected() })
        menu.addItem(.separator())
        // S-021 without the mouse (S-031): the filter, ⌥⌘1 to ⌥⌘3.
        for (index, filter) in HistoryFilter.allCases.enumerated() {
            let entry = item(filter.title, key: "\(index + 1)", modifiers: [.command, .option]) { controller.history.filter = filter }
            entry.state = controller.history.filter == filter ? .on : .off
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        menu.addItem(item(undo.undoMenuItemTitle, key: "z", enabled: undo.canUndo) { controller.undo() })
        menu.addItem(item(undo.redoMenuItemTitle, key: "z", modifiers: [.command, .shift], enabled: undo.canRedo) { controller.redo() })
        menu.addItem(.separator())
        // S-024: it erases for good, so it asks first; ⇧⌘⌫ as «Очистить Корзину» in Finder (S-031).
        menu.addItem(item("Очистить Историю…", key: "\u{8}", modifiers: [.command, .shift], enabled: controller.canClearHistory) {
            controller.confirmClearHistory()
        })
        menu.addItem(.separator())
        menu.addItem(item("Сочетания клавиш", key: "/") { controller.toggleShortcuts() })
        menu.addItem(item("Настройки…", key: ",", enabled: controller.openSettings != nil) { controller.showSettings() })
        menu.addItem(.separator())
        menu.addItem(item("Завершить Barlist", key: "q") { controller.quit() })
        return menu
    }

    /// «Восстановить», shown with ⌘R (S-022).
    static func restoreItem(enabled: Bool = true, action: @escaping () -> Void) -> NSMenuItem {
        item("Восстановить", key: "r", enabled: enabled, action: action)
    }

    /// The move commands, with the keys `TaskListController.handleListKey` reads.
    static let moves: [(String, String, TaskStore.MoveDirection)] = [
        ("Переместить вверх", String(UnicodeScalar(NSUpArrowFunctionKey)!), .up),
        ("Переместить вниз", String(UnicodeScalar(NSDownArrowFunctionKey)!), .down),
        ("Переместить в проект выше", "]", .intoProjectAbove),
        ("Вынести из проекта", "[", .outOfProject),
    ]

    /// «Переместить в» (S-051): a submenu with «Входящие» (for a task) or
    /// «Верхний уровень» (for a project), then every project as an
    /// indented tree. The row's place now is checked; a project's own
    /// subtree cannot be picked. Disabled with no row, for a done task and during a search.
    static func moveToItem(for item: TreeItem?, controller: TaskListController) -> NSMenuItem {
        let entry = NSMenuItem(title: moveToTitle, action: nil, keyEquivalent: "")
        guard let item, item != .inbox, controller.canMoveTo(item) else {
            entry.isEnabled = false
            return entry
        }
        let submenu = NSMenu(title: moveToTitle)
        submenu.autoenablesItems = false
        let tree = controller.fullTree
        func add(_ title: String, level: Int, parent: UUID?) {
            let choice = self.item(shortened(title), key: "", modifiers: [], enabled: controller.canMove(item, into: parent)) {
                controller.move(item, into: parent)
            }
            if choice.title != title { choice.toolTip = title }
            // A menu indents 1 level by a few points only; two make the tree readable.
            choice.indentationLevel = min(level * 2, 15)
            let target = parent.map(TreeItem.project) ?? (item.isTask ? .inbox : nil)
            if tree.parent(of: item) == target { choice.state = .on }
            submenu.addItem(choice)
        }
        add(item.isTask ? "Входящие" : topLevelTitle, level: 0, parent: nil)
        if !tree.children(of: nil).filter(\.isProject).isEmpty { submenu.addItem(.separator()) }
        func walk(_ parent: TreeItem?, level: Int) {
            for child in tree.children(of: parent) where child.isProject {
                guard let uid = child.uid else { continue }
                add(tree.title(of: child), level: level, parent: uid)
                walk(child, level: level + 1)
            }
        }
        walk(nil, level: 0)
        entry.submenu = submenu
        return entry
    }

    static let moveToTitle = "Переместить в"

    /// A long project name, cut in the middle as in the tree, so the submenu stays narrow.
    static func shortened(_ title: String, limit: Int = 40) -> String {
        guard title.count > limit else { return title }
        let keep = limit - 1
        return String(title.prefix(keep - keep / 2)) + "…" + String(title.suffix(keep / 2))
    }
    static let topLevelTitle = "Верхний уровень"

    /// «Переименовать», shown with Return (it is a list key, not a menu shortcut).
    static func renameItem(enabled: Bool = true, action: @escaping () -> Void) -> NSMenuItem {
        item("Переименовать", key: "\r", modifiers: [], enabled: enabled, action: action)
    }

    /// «Убрать срок», shown with ⇧⌘D (S-060).
    static func clearDueItem(enabled: Bool = true, action: @escaping () -> Void) -> NSMenuItem {
        item("Убрать срок", key: "d", modifiers: [.command, .shift], enabled: enabled, action: action)
    }

    /// «Скопировать номер» (⇧⌘C, S-062): one number copies at once; several
    /// open a submenu with each, the first with ⇧⌘C. Nil with no number.
    static func copyPhoneItem(_ phones: [PhoneNumbers.Match], controller: TaskListController) -> NSMenuItem? {
        guard let first = phones.first else { return nil }
        if phones.count == 1 {
            return item(copyPhoneTitle, key: "c", modifiers: [.command, .shift]) { controller.copyPhone(first.text) }
        }
        let entry = NSMenuItem(title: copyPhoneTitle, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: copyPhoneTitle)
        submenu.autoenablesItems = false
        for (index, phone) in phones.enumerated() {
            submenu.addItem(item(phone.text, key: index == 0 ? "c" : "", modifiers: index == 0 ? [.command, .shift] : []) {
                controller.copyPhone(phone.text)
            })
        }
        entry.submenu = submenu
        return entry
    }

    static let copyPhoneTitle = "Скопировать номер"

    /// «Удалить», shown with ⌘⌫.
    static func deleteItem(enabled: Bool = true, action: @escaping () -> Void) -> NSMenuItem {
        item("Удалить", key: "\u{8}", enabled: enabled, action: action)
    }

    static func item(_ title: String, key: String, modifiers: NSEvent.ModifierFlags = .command,
                             enabled: Bool = true, action: @escaping () -> Void) -> NSMenuItem {
        let target = MenuAction(action)
        let item = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: key)
        item.target = target
        item.representedObject = target
        item.keyEquivalentModifierMask = modifiers
        item.isEnabled = enabled
        return item
    }
}

/// Runs a menu item's closure. The item keeps it alive as its representedObject.
final class MenuAction: NSObject {
    private let handler: () -> Void
    init(_ handler: @escaping () -> Void) { self.handler = handler }
    @objc func run() { handler() }
}

/// The "…" button. AppKit, so the menu drops from the button itself and
/// VoiceOver reads «Ещё действия, меню».
struct FooterMenuButton: NSViewRepresentable {
    let controller: TaskListController

    func makeNSView(context: Context) -> MenuButton {
        let button = MenuButton()
        button.controller = controller
        return button
    }

    func updateNSView(_ button: MenuButton, context: Context) {
        button.controller = controller
    }

    final class MenuButton: NSButton {
        weak var controller: TaskListController?
        /// The self-test and snapshots read the menu while it is open.
        static var onMenuOpen: ((NSMenu) -> Void)?

        convenience init() {
            self.init(frame: .zero)
            image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: FooterMenu.label)
            imagePosition = .imageOnly
            bezelStyle = .accessoryBarAction
            isBordered = false
            toolTip = FooterMenu.label
            setAccessibilityLabel(FooterMenu.label)
            setAccessibilityRole(.menuButton)
            target = self
            action = #selector(open)
        }

        override var acceptsFirstResponder: Bool { true }

        @objc func open() {
            guard let controller else { return }
            controller.finishRename()
            let menu = FooterMenu.make(for: controller)
            Self.onMenuOpen?(menu)
            // Up from the footer, right edges lined up. The point is the menu's top left.
            let size = menu.size
            let top = isFlipped ? bounds.minY - size.height - 4 : bounds.maxY + size.height + 4
            menu.popUp(positioning: nil, at: NSPoint(x: bounds.maxX - size.width, y: top), in: self)
        }

        override var intrinsicContentSize: NSSize { NSSize(width: 28, height: 28) }
    }
}
