import AppKit
import SwiftUI

/// The "…" menu in the panel's footer (S-008, S-011): every panel action that has
/// no button of its own, with its shortcut. An AppKit menu, built fresh on
/// each click, so titles like «Отменить удаление» and the enabled state are
/// always current, and the self-test can read the real items.
enum FooterMenu {
    static let label = "Ещё действия"

    static func make(for controller: TaskListController) -> NSMenu {
        let menu = NSMenu(title: label)
        menu.autoenablesItems = false
        let undo = controller.undoManager
        menu.addItem(item("Новый проект", key: "n", modifiers: [.command, .shift]) { controller.newProjectCommand() })
        menu.addItem(.separator())
        menu.addItem(item(undo.undoMenuItemTitle, key: "z", enabled: undo.canUndo) { controller.undo() })
        menu.addItem(item(undo.redoMenuItemTitle, key: "z", modifiers: [.command, .shift], enabled: undo.canRedo) { controller.redo() })
        menu.addItem(.separator())
        menu.addItem(item("Настройки…", key: ",", enabled: controller.openSettings != nil) { controller.showSettings() })
        menu.addItem(.separator())
        menu.addItem(item("Завершить Barlist", key: "q") { controller.quit() })
        return menu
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
