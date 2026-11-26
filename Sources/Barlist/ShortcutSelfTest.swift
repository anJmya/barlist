import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts

/// Self-test checks for the global shortcut (S-030, S-041).
extension SelfTest {
    // MARK: S-030

    static func shortcutChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let status = delegate.statusItem!
        let tasks = delegate.tasks
        if panel.isVisible { controller.close() }
        try? await Task.sleep(for: .seconds(0.4))

        check("S-030 the shortcut starts as ⌃⌥Space", KeyboardShortcuts.Name.togglePanel.initialShortcut == GlobalShortcut.standard)
        let shortcut = GlobalShortcut.current
        check("S-030 a shortcut is set and enabled", shortcut != nil && KeyboardShortcuts.isEnabled(for: .togglePanel))
        if let shortcut {
            let taken = carbonRegistrationExists(shortcut)
            check("S-030 the shortcut holds a Carbon hot key (no permission needed)", taken.held, taken.detail)
            check("S-030 the icon's hint names the shortcut", status.item.button?.toolTip == "Открыть Barlist (\(GlobalShortcut.text(shortcut)))",
                  status.item.button?.toolTip ?? "nil")
        }
        check("S-030 the default hint reads «Открыть Barlist (⌃⌥Space)»", GlobalShortcut.text(GlobalShortcut.standard) == "⌃⌥Space")

        // A press, as a real key event when Barlist may post one, else the shortcut's handler.
        let real = shortcut.map { pressShortcut($0) } ?? false
        let how = real ? "a real ⌃⌥Space" : "the shortcut's handler"
        let frontBefore = NSWorkspace.shared.frontmostApplication
        if !real { status.shortcutPressed() }
        try? await Task.sleep(for: .seconds(0.4))
        let key = await waitForKey(panel)
        check("S-030 \(how) opens the panel under the icon", panel.isVisible && controller.state.isOpen, key.detail)
        await waitUntil { (panel.firstResponder as? NSTextView)?.delegate as? NSTextField === tasks.addField }
        check("S-030 the new task field has focus at once", (panel.firstResponder as? NSTextView)?.delegate as? NSTextField === tasks.addField
              && controller.state.focus == .newTask)
        check("S-030 the app in front stays in front", NSWorkspace.shared.frontmostApplication == frontBefore,
              "\(frontBefore?.localizedName ?? "-") -> \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-")")
        check("S-030 the panel can show over a full-screen app", panel.collectionBehavior.isSuperset(of: [.fullScreenAuxiliary, .canJoinAllSpaces]))

        typeText("с хоткея", into: panel)
        if !(shortcut.map { pressShortcut($0) } ?? false) { status.shortcutPressed() }
        try? await Task.sleep(for: .seconds(0.4))
        check("S-030 pressing it again closes the panel", !panel.isVisible && !controller.state.isOpen)
        check("S-030 the keyboard goes back to the app before", NSWorkspace.shared.frontmostApplication == frontBefore && !panel.isKeyWindow,
              "front \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-")")
        tasks.addField?.stringValue = ""
    }

    /// Tries to register the same combination once more. Carbon refuses a
    /// combination that is already registered, which proves KeyboardShortcuts holds it.
    static func carbonRegistrationExists(_ shortcut: KeyboardShortcuts.Shortcut) -> (held: Bool, detail: String) {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x42_4C_53_54), id: 99)  // 'BLST'
        let result = RegisterEventHotKey(UInt32(shortcut.carbonKeyCode), UInt32(shortcut.carbonModifiers), id,
                                         GetEventDispatcherTarget(), 0, &ref)
        if result == noErr, let ref { UnregisterEventHotKey(ref) }
        return (result == OSStatus(eventHotKeyExistsErr), "RegisterEventHotKey returned \(result)")
    }

    /// Posts the shortcut as real key events, when macOS lets Barlist post
    /// events (it asks for Accessibility for that; the self-test never asks).
    static func pressShortcut(_ shortcut: KeyboardShortcuts.Shortcut) -> Bool {
        guard CGPreflightPostEventAccess() else { return false }
        let source = CGEventSource(stateID: .hidSystemState)
        let code = CGKeyCode(shortcut.carbonKeyCode)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else { return false }
        var flags: CGEventFlags = []
        if shortcut.modifiers.contains(.control) { flags.insert(.maskControl) }
        if shortcut.modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if shortcut.modifiers.contains(.shift) { flags.insert(.maskShift) }
        if shortcut.modifiers.contains(.command) { flags.insert(.maskCommand) }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }
}
