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
        await closePanel(controller)

        check("S-030 the shortcut starts as ⌃⌥Space", KeyboardShortcuts.Name.togglePanel.initialShortcut == GlobalShortcut.standard)
        let shortcut = GlobalShortcut.current
        check("S-030 a shortcut is set and enabled", shortcut != nil && KeyboardShortcuts.isEnabled(for: .togglePanel))
        if let shortcut {
            let taken = carbonRegistrationExists(shortcut)
            check("S-030 the shortcut holds a Carbon hot key (no permission needed)", taken.held, taken.detail)
            check("S-030 the icon's hint names the shortcut", status.item.button?.toolTip == "Открыть Barlist (\(GlobalShortcut.text(shortcut)))",
                  status.item.button?.toolTip ?? "nil")
        }
        check("S-030 the default hint reads «Открыть Barlist (⌃⌥Пробел)», as the recorder in Settings writes it",
              GlobalShortcut.text(GlobalShortcut.standard) == "⌃⌥Пробел" && GlobalShortcut.standard.description == "⌃⌥Пробел",
              GlobalShortcut.text(GlobalShortcut.standard))

        // A press, as a real key event when Barlist may post one, else the shortcut's handler.
        let real = shortcut.map { pressShortcut($0) } ?? false
        let how = real ? "a real ⌃⌥Space" : "the shortcut's handler"
        let frontBefore = NSWorkspace.shared.frontmostApplication
        if !real { status.shortcutPressed() }
        await waitUntil { panel.isVisible }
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
        await waitUntil { !panel.isVisible }
        check("S-030 pressing it again closes the panel", !panel.isVisible && !controller.state.isOpen)
        check("S-030 the keyboard goes back to the app before", NSWorkspace.shared.frontmostApplication == frontBefore && !panel.isKeyWindow,
              "front \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-")")
        tasks.addField?.stringValue = ""
    }

    // MARK: S-041

    static func shortcutChangeChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let panel = controller.panel!
        let status = delegate.statusItem!
        typealias Shortcut = KeyboardShortcuts.Shortcut

        // The rule the recorder applies.
        let rejected: [Shortcut] = [Shortcut(.space, modifiers: [.option]), Shortcut(.k, modifiers: [.option, .shift]),
                                    Shortcut(.space, modifiers: [.shift])]
        let accepted: [Shortcut] = [GlobalShortcut.standard, Shortcut(.space, modifiers: [.command, .shift]),
                                    Shortcut(.b, modifiers: [.control, .option]), Shortcut(.f5)]
        check("S-041 combinations with only ⌥ and ⇧ are refused with the explanation",
              rejected.allSatisfy { GlobalShortcut.validate($0) == .disallow(reason: GlobalShortcut.rejection) })
        check("S-041 combinations with ⌘ or ⌃, and a bare function key, are accepted",
              accepted.allSatisfy { GlobalShortcut.validate($0) == .allow })

        // The recorder itself in Settings: its placeholder comes from
        // KeyboardShortcuts' strings, so this also proves the bundle loads.
        if !controller.isOpen { controller.show(below: status.anchor) }
        _ = await waitForKey(panel)
        delegate.model.settingsTab = .general
        delegate.tasks.showSettings()
        await waitUntil { SettingsWindow.current?.isVisible == true }
        // No condition to wait for: AppKit settles the first responder after the window turns key.
        try? await Task.sleep(for: .seconds(0.3))
        let recorder = SettingsWindow.current?.contentView.flatMap { findRecorder(in: $0) }
        // The placeholder in the Mac's language, read from the bundle build.sh copies;
        // the raw key «record_shortcut» would mean the strings did not load.
        let strings = Bundle.main.resourceURL.flatMap { Bundle(url: $0.appending(path: "KeyboardShortcuts_KeyboardShortcuts.bundle")) }
        let expected = strings?.localizedString(forKey: "record_shortcut", value: nil, table: nil)
        let placeholder = recorder?.placeholderString
        print("NOTE S-041 recorder placeholder «\(placeholder ?? "nil")» (\(strings?.preferredLocalizations.first ?? "no bundle"))")
        check("S-041 Settings shows the shortcut recorder, with KeyboardShortcuts' strings loaded",
              recorder != nil && placeholder != nil && placeholder != "record_shortcut" && placeholder == expected,
              "recorder \(recorder != nil) placeholder \(placeholder ?? "nil") expected \(expected ?? "nil")")
        check("S-041 Settings opens with the recorder not recording", recorder.map { SettingsWindow.current?.firstResponder !== $0.currentEditor() } ?? false)
        SettingsWindow.current?.close()
        await waitUntil { SettingsWindow.current?.isVisible != true }

        // A new shortcut, stored the way the recorder stores it.
        let before = GlobalShortcut.current
        let new = Shortcut(.b, modifiers: [.control, .option])
        KeyboardShortcuts.setShortcut(new, for: .togglePanel)
        await waitUntil { carbonRegistrationExists(new).held }
        check("S-041 the new shortcut holds a Carbon hot key at once", carbonRegistrationExists(new).held, carbonRegistrationExists(new).detail)
        if let before, before != new {
            check("S-041 the old shortcut is free again", !carbonRegistrationExists(before).held, carbonRegistrationExists(before).detail)
        }
        check("S-041 the icon's hint shows the new shortcut", status.item.button?.toolTip == "Открыть Barlist (⌃⌥B)", status.item.button?.toolTip ?? "nil")
        let stored = UserDefaults.standard.string(forKey: "KeyboardShortcuts_togglePanel")
            .flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
        check("S-041 the new shortcut is saved for the next launch", stored == new, "\(stored.map(GlobalShortcut.text) ?? "nil")")
        await closePanel(controller)
        if pressShortcut(new) {
            await waitUntil { panel.isVisible }
            check("S-041 a real press of the new shortcut opens the panel", panel.isVisible)
            controller.close()
        } else {
            print("NOTE S-041 Barlist may not post key events: the new shortcut was not pressed for real")
        }

        // Cleared: no hot key, plain hint.
        KeyboardShortcuts.setShortcut(nil, for: .togglePanel)
        await waitUntil { status.item.button?.toolTip == "Открыть Barlist" }
        check("S-041 a cleared shortcut leaves the plain hint", status.item.button?.toolTip == "Открыть Barlist")

        // Put the person's shortcut back.
        KeyboardShortcuts.setShortcut(before, for: .togglePanel)
        await waitUntil { GlobalShortcut.current == before }
        check("S-041 the shortcut from before the test is back", GlobalShortcut.current == before)
    }

    static func findRecorder(in view: NSView) -> KeyboardShortcuts.RecorderCocoa? {
        if let recorder = view as? KeyboardShortcuts.RecorderCocoa { return recorder }
        return view.subviews.lazy.compactMap { findRecorder(in: $0) }.first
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
