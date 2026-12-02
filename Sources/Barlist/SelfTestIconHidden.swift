import AppKit

/// Self-test checks for the shortcut while macOS hides the status item
/// (S-030, S-001): no room right of the notch, or turned off in System
/// Settings > Menu Bar. The panel used to open under the hidden icon, below
/// the bottom edge of the screen.
extension SelfTest {
    static func iconHiddenChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let status = delegate.statusItem!
        let tasks = delegate.tasks
        if panel.isVisible { controller.close() }
        try? await Task.sleep(for: .seconds(0.4))

        // What macOS 26 reports, measured on a 1710×1112 pt screen with a notch.
        let screen = NSRect(x: 0, y: 0, width: 1710, height: 1112)  // grid: ok screen and item frames measured on macOS 26
        let visible = NSRect(x: 0, y: 0, width: 1710, height: 1074)  // grid: ok screen and item frames measured on macOS 26
        check("S-030 an item in the menu bar counts as shown",
              StatusItemController.isOnMenuBar(NSRect(x: 1019, y: 1082, width: 60, height: 22), screens: [screen]))  // grid: ok screen and item frames measured on macOS 26
        check("S-030 an item macOS pushed off the menu bar counts as hidden",
              !StatusItemController.isOnMenuBar(NSRect(x: 8, y: -30, width: 60, height: 22), screens: [screen])  // grid: ok screen and item frames measured on macOS 26
              && !StatusItemController.isOnMenuBar(NSRect(x: 8, y: -11, width: 60, height: 22), screens: [screen])  // grid: ok screen and item frames measured on macOS 26
              && !StatusItemController.isOnMenuBar(.zero, screens: [screen]))
        let under = PanelController.frame(below: NSRect(x: 8, y: -30, width: 60, height: 22),  // grid: ok screen and item frames measured on macOS 26
                                          size: NSSize(width: 360, height: 480), screen: screen, visible: visible)
        check("S-030 a panel hung from an off-screen anchor is kept on screen", screen.contains(under), "\(under)")
        let fallback = PanelController.fallbackFrame(size: NSSize(width: 360, height: 480), screen: screen, visible: visible)
        check("S-030 the fallback place is under the menu bar at the right edge",
              visible.contains(fallback) && fallback.maxY >= visible.maxY - 8 && fallback.maxX >= visible.maxX - 8, "\(fallback)")

        // Normal mode, when the icon is on the menu bar now.
        let shown = status.isOnMenuBar
        if shown {
            status.shortcutPressed()
            try? await Task.sleep(for: .seconds(0.4))
            let anchor = status.anchor
            let gap = anchor.minY - panel.frame.maxY
            check("S-030 with the icon shown the shortcut opens the panel under it, with no hint",
                  panel.isVisible && gap >= 0 && gap <= 8 && !controller.state.showsIconHiddenHint,
                  "anchor \(anchor) panel \(panel.frame)")
            controller.close()
            try? await Task.sleep(for: .seconds(0.4))
        } else {
            print("NOTE macOS hides this run's status item (crowded menu bar): \(status.anchor); normal placement checked by math only")
        }

        // Hide the real item, as macOS does: its window moves off the screen.
        status.item.isVisible = false
        for _ in 0..<30 where status.isOnMenuBar { try? await Task.sleep(for: .seconds(0.1)) }
        check("S-030 a hidden status item counts as hidden", !status.isOnMenuBar, "anchor \(status.anchor)")

        controller.state.resetIconHiddenHint()
        status.shortcutPressed()
        try? await Task.sleep(for: .seconds(0.4))
        let key = await waitForKey(panel)
        let frame = panel.frame
        let home = NSScreen.screens.first { $0.frame.contains(frame) }
        check("S-030 with the icon hidden the shortcut opens the panel", panel.isVisible && controller.state.isOpen, key.detail)
        check("S-030 the panel is fully on one screen", home != nil, "panel \(frame) screens \(NSScreen.screens.map(\.frame))")
        if let home {
            check("S-030 the panel sits under the menu bar at the right edge",
                  frame.maxY <= home.visibleFrame.maxY && frame.maxY >= home.visibleFrame.maxY - 8
                  && frame.maxX >= home.visibleFrame.maxX - 8 - 1,
                  "panel \(frame) visible \(home.visibleFrame)")
        }
        check("S-030 the panel says the icon is hidden", controller.state.showsIconHiddenHint)
        await waitUntil { (panel.firstResponder as? NSTextView)?.delegate as? NSTextField === tasks.addField }
        check("S-030 the new task field has focus with the icon hidden",
              (panel.firstResponder as? NSTextView)?.delegate as? NSTextField === tasks.addField)
        check("S-030 «Настройки строки меню…» has System Settings to open it",
              MenuBarSettings.url.scheme == "x-apple.systempreferences"
              && NSWorkspace.shared.urlForApplication(toOpen: MenuBarSettings.url) != nil)
        controller.state.dismissIconHiddenHint()
        check("S-030 ✕ hides the hint", !controller.state.showsIconHiddenHint)
        if panel.isVisible {
            status.shortcutPressed()
            try? await Task.sleep(for: .seconds(0.4))
            check("S-030 the shortcut closes the panel with the icon hidden", !panel.isVisible)
        } else {
            print("NOTE the panel closed by itself before the second press: \(panel.lastDismissReason)")
        }
        if panel.isVisible { controller.close() }

        // The icon comes back: the hint goes with it.
        status.item.isVisible = true
        controller.state.resetIconHiddenHint()
        for _ in 0..<30 where !status.isOnMenuBar { try? await Task.sleep(for: .seconds(0.1)) }
        if shown {
            try? await Task.sleep(for: .seconds(0.4))
            status.shortcutPressed()
            try? await Task.sleep(for: .seconds(0.4))
            check("S-030 with the icon back the panel hangs under it again, with no hint",
                  panel.isVisible && !controller.state.showsIconHiddenHint && status.anchor.minY - panel.frame.maxY >= 0,
                  "anchor \(status.anchor) panel \(panel.frame)")
            controller.close()
            try? await Task.sleep(for: .seconds(0.4))
        }
        check("S-030 the status item is visible again after the test", status.item.isVisible)
    }
}
