import AppKit
import ServiceManagement

/// Self-test checks for Settings and the system hooks (M5). Kept apart from
/// SelfTest.swift so the panel checks and these grow on their own.
extension SelfTest {
    // MARK: S-040

    static func settingsWindowChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let tasks = delegate.tasks
        let me = NSRunningApplication.current
        // S-052: the compiled Icon Composer icon is in the bundle, so Finder,
        // Login Items and Settings («Основные», the last row) show it.
        let resources = Bundle.main.resourceURL
        check("S-052 the bundle holds the Liquid Glass icon (Assets.car, AppIcon.icns, CFBundleIconName AppIcon)",
              resources.map { FileManager.default.fileExists(atPath: $0.appending(path: "Assets.car").path)
                  && FileManager.default.fileExists(atPath: $0.appending(path: "AppIcon.icns").path) } == true
              && Bundle.main.object(forInfoDictionaryKey: "CFBundleIconName") as? String == "AppIcon"
              && NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath).representations.count > 0)
        // The panel's content sets `openSettings` once it has appeared.
        if !controller.isOpen { controller.show(below: delegate.statusItem.anchor) }
        _ = await waitForKey(controller.panel)
        let frontBefore = NSWorkspace.shared.frontmostApplication
        print("NOTE S-040 front app before ⌘, \(frontBefore?.localizedName ?? "-"), Barlist active \(NSApp.isActive)")
        check("S-040 «Настройки…» is available from the panel", tasks.openSettings != nil)

        sendKeyEquivalent(",", in: controller.panel)
        await waitUntil { SettingsWindow.current?.isVisible == true && SettingsWindow.current?.isKeyWindow == true }
        guard let window = SettingsWindow.current, window.isVisible else {
            check("S-040 ⌘, in the panel opens the Settings window", false, "no Settings window")
            return
        }
        check("S-040 ⌘, in the panel opens the Settings window", true)
        check("S-040 the Settings window is key and Barlist is active", window.isKeyWindow && NSApp.isActive,
              "key \(window.isKeyWindow) active \(NSApp.isActive) front \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-")")
        // AppKit picks a first control when the window turns key; noInitialFocus clears it.
        // No condition to wait for: AppKit settles the first responder after the window turns key.
        try? await Task.sleep(for: .seconds(0.3))
        let focus = window.firstResponder
        check("S-040 Settings opens with nothing focused (the recorder not selected)", focus == nil || focus === window,
              "first responder \(focus.map { String(describing: type(of: $0)) } ?? "nil")")
        let top = frontmostNormalWindowOwner()
        check("S-040 the Settings window is above every other app's windows", top == me.processIdentifier,
              "top window belongs to pid \(top.map(String.init) ?? "-"), Barlist is \(me.processIdentifier)")
        check("S-040 the panel closes when Settings opens", !controller.panel.isVisible)
        check("S-040 Barlist stays a menu bar app (no Dock icon)", NSApp.activationPolicy() == .accessory)

        // A second open brings the same window forward, not a new one.
        controller.show(below: delegate.statusItem.anchor)
        _ = await waitForKey(controller.panel)
        tasks.showSettings()
        await waitUntil { NSApp.windows.contains { $0.isVisible && $0.level == .normal } }
        // The panel and the status item sit on higher levels; Settings is the only ordinary window.
        let settingsWindows = NSApp.windows.filter { $0.isVisible && $0.level == .normal }
        check("S-040 opening again keeps one Settings window, in front", settingsWindows.count == 1 && window.isKeyWindow,
              "\(settingsWindows.count) windows")

        window.performClose(nil)
        await waitUntil { !window.isVisible }
        check("S-040 closing Settings closes the window", !window.isVisible)
        if let frontBefore, frontBefore != me {
            // macOS hands activation back asynchronously.
            await waitUntil(timeout: 2) { !NSApp.isActive && NSWorkspace.shared.frontmostApplication == frontBefore }
            check("S-040 closing Settings gives the keyboard back to \(frontBefore.localizedName ?? "the app before")",
                  !NSApp.isActive && NSWorkspace.shared.frontmostApplication == frontBefore,
                  "front \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-")")
        } else {
            print("NOTE S-040 hand-back not checked: Barlist was the front app before ⌘,")
        }
    }

    /// The process that owns the topmost ordinary window on screen (layer 0).
    /// Window owners and layers need no Screen Recording permission; titles would.
    static func frontmostNormalWindowOwner() -> pid_t? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let first = list.first { ($0[kCGWindowLayer as String] as? Int) == 0 && (($0[kCGWindowAlpha as String] as? Double) ?? 1) > 0 }
        return (first?[kCGWindowOwnerPID as String] as? Int).map { pid_t($0) }
    }
}

extension SelfTest {
    // MARK: S-042

    /// Reads the real status and walks the states with a simulated one:
    /// the self-test never adds Barlist to the Mac's real login items.
    static func loginItemChecks(_ delegate: AppDelegate) async {
        let item = LoginItem.shared
        item.simulated = nil
        let real = SMAppService.mainApp.status
        check("S-042 the switch reads SMAppService.mainApp.status", item.status == real, "\(item.status.rawValue) vs \(real.rawValue)")
        check("S-042 the switch is on only when macOS has Barlist as a login item",
              item.isOn == (real == .enabled || real == .requiresApproval), "status \(real.rawValue)")

        item.simulated = .requiresApproval
        check("S-042 waiting for approval keeps the switch on and asks for approval", item.isOn && item.needsApproval)
        item.set(false)
        check("S-042 turning it off clears the approval request", !item.isOn && !item.needsApproval && item.error == nil)
        item.set(true)
        check("S-042 turning it on shows it on", item.isOn && item.status == .enabled)
        item.simulated = .notFound
        check("S-042 an app macOS cannot find shows the switch off", !item.isOn)
        item.simulated = nil
        check("S-042 the real status is back after the simulation", item.status == SMAppService.mainApp.status)
    }
}
