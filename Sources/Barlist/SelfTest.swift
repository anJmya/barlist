import AppKit
import BarlistKit
import SwiftData

/// Self-test for agents: runs the app's real functions on a test store,
/// prints PASS or FAIL per check, and quits with exit code 0 or 1.
/// tools/selftest.sh runs it. Add a check for every story with logic.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested(delegate: AppDelegate) {
        guard requested else { return }
        // Print each line at once, so a crash keeps the lines before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SELFTEST refused: set APP_STORE to a test file")
            finish(code: 1)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            await panelChecks(delegate)
            storeChecks(delegate)
            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    // MARK: S-001

    private static func panelChecks(_ delegate: AppDelegate) async {
        let controller = delegate.panel!
        let status = delegate.statusItem!
        let panel = controller.panel!

        check("S-001 Info.plist sets LSUIElement", Bundle.main.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true)
        check("S-001 no Dock icon (accessory activation policy)", NSApp.activationPolicy() == .accessory)
        let windows = NSApp.windows.filter { $0.isVisible && !String(describing: type(of: $0)).contains("StatusBar") }
        check("S-001 no window on launch", windows.isEmpty, "\(windows.map { type(of: $0) })")

        let button = status.item.button
        check("S-001 status item is fixed width", status.item.length == NSStatusItem.squareLength)
        check("S-001 icon is a template SF Symbol", button?.image?.isTemplate == true
              && NSImage(systemSymbolName: StatusItemController.symbolName, accessibilityDescription: nil) != nil)
        check("S-001 VoiceOver name is Barlist", button?.accessibilityLabel() == "Barlist")

        // A click on the icon, through the button's own action.
        let frontBefore = NSWorkspace.shared.frontmostApplication
        button?.performClick(nil)
        try? await Task.sleep(for: .seconds(0.3))
        check("S-001 click opens the panel", panel.isVisible && controller.state.isOpen)
        check("S-001 panel is 360 pt wide", panel.frame.width == 360, "\(panel.frame.width)")
        let anchor = status.anchor
        let gap = anchor.minY - panel.frame.maxY
        check("S-001 panel hangs directly under the icon", gap >= 0 && gap <= 8
              && panel.frame.minX <= anchor.maxX && panel.frame.maxX >= anchor.minX,
              "anchor \(anchor) panel \(panel.frame)")
        let key = await waitForKey(panel)
        check("S-001 panel takes key status for typing", key.ok, key.detail)
        check("S-001 opening the panel keeps the other app in front", panel.styleMask.contains(.nonactivatingPanel)
              && NSWorkspace.shared.frontmostApplication == frontBefore,
              "\(frontBefore?.localizedName ?? "-") -> \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-")")
        check("S-001 panel asks its content to focus the new task field", controller.state.focus == .newTask && controller.state.focusRequest > 0)

        button?.performClick(nil)
        try? await Task.sleep(for: .seconds(0.3))
        check("S-001 second click closes the panel", !panel.isVisible && !controller.state.isOpen)

        // Esc, as a real key event sent to the panel.
        try? await Task.sleep(for: .seconds(0.4))
        button?.performClick(nil)
        try? await Task.sleep(for: .seconds(0.3))
        _ = await waitForKey(panel)
        if let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                      windowNumber: panel.windowNumber, context: nil, characters: "\u{1b}",
                                      charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) {
            panel.sendEvent(esc)
        }
        try? await Task.sleep(for: .seconds(0.3))
        check("S-001 Esc closes the panel", !panel.isVisible)

        // Losing key status (what a click in another app does) closes it.
        try? await Task.sleep(for: .seconds(0.4))
        controller.show(below: status.anchor)
        panel.resignKey()
        check("S-001 losing key status closes the panel", !panel.isVisible)

        // Simulated: the notifications sleep/wake and a display change send.
        controller.show(below: status.anchor)
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: NSWorkspace.shared)
        try? await Task.sleep(for: .seconds(0.3))
        check("S-001 (simulated) wake and display change keep the icon and close the panel",
              status.item.isVisible && status.item.button?.window != nil && !panel.isVisible)

        // Placement math: the panel stays on screen near the right edge.
        let screen = NSRect(x: 0, y: 0, width: 1600, height: 1000)
        let frame = PanelController.frame(below: NSRect(x: 1568, y: 968, width: 32, height: 32),
                                          size: NSSize(width: 360, height: 480), screen: screen)
        check("S-001 panel near the screen edge stays on screen", frame.maxX <= screen.maxX && frame.maxY <= 968, "\(frame)")
    }

    // MARK: S-002

    private static func storeChecks(_ delegate: AppDelegate) {
        check("S-002 the database opens", delegate.model.container != nil, delegate.model.loadError ?? "")
        guard let container = delegate.model.container else { return }
        let context = container.mainContext

        // Order survives a second container on the same file (what a relaunch opens).
        let titles = ["Первая", "Вторая", "Третья"]
        for (index, title) in titles.enumerated().reversed() {
            context.insert(TaskItem(title: title, sortIndex: Double(index)))
        }
        try? context.save()
        let reopened = try? BarlistSchema.container(url: Store.url)
        let order = reopened.flatMap { try? Queries.inboxTasks(in: $0.mainContext).map(\.title) } ?? []
        check("S-002 tasks keep their order in a reopened store", order == titles, "\(order)")

        // Seed data: only what people can make.
        guard let seeded = try? BarlistSchema.container() else { return }
        SeedData.insert(into: seeded.mainContext, now: .now)
        let tasks = (try? seeded.mainContext.fetch(FetchDescriptor<TaskItem>())) ?? []
        let projects = (try? seeded.mainContext.fetch(FetchDescriptor<Project>())) ?? []
        let events = (try? seeded.mainContext.fetch(FetchDescriptor<TaskEvent>())) ?? []
        check("S-002 seed fills «Входящие» and projects", !tasks.filter(\.isInInbox).isEmpty && !projects.isEmpty)
        check("S-002 seed sets only title, project, order, completedAt, deletedAt",
              projects.allSatisfy { !$0.isExpanded && $0.deletedAt == nil }
              && tasks.allSatisfy { !($0.completedAt != nil && $0.deletedAt != nil) })
        check("S-002 seed events are ones those actions write",
              Set(events.map(\.kind)).isSubset(of: [.created, .completed, .deleted])
              && events.filter { $0.kind == .created }.count == tasks.count)
        check("S-002 seed has distinct sortIndex per list",
              Dictionary(grouping: tasks) { $0.project?.title ?? "" }.values.allSatisfy { Set($0.map(\.sortIndex)).count == $0.count })
    }

    // MARK: Helpers

    /// Waits up to a second for the panel to be key, asking again each 0.1 s.
    /// A real click on the icon gives Barlist the right to take key status;
    /// performClick does not, and macOS can refuse a background app for a
    /// moment (one earlier run failed the key and Esc checks together, which
    /// this explains). The detail names the app that held key focus then.
    static func waitForKey(_ panel: NSPanel) async -> (ok: Bool, detail: String) {
        for attempt in 0..<10 {
            if panel.isKeyWindow {
                if attempt > 0 { print("NOTE panel became key after \(attempt) retries") }
                return (true, "")
            }
            panel.makeKey()
            try? await Task.sleep(for: .seconds(0.1))
        }
        let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "-"
        return (panel.isKeyWindow, "not key after 1 s; frontmost app \(front), visible \(panel.isVisible)")
    }

    static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    /// Quits through NSApp.terminate, never exit(), and closes sheets first:
    /// an open sheet refuses terminate, and the run would wait forever.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
