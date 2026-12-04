import AppKit
import IOKit.pwr_mgt
import BarlistKit
import SwiftData
import SwiftUI

/// Screenshot mode for agents (tools/snap.sh).
///   APP_STORE=<test store> APP_SNAPSHOT=<dir> Barlist
/// writes <page>-light.png and <page>-dark.png for every page in `pages`,
/// each with a <page>-<mode>-layout.json of the grid probes
/// (tools/check-layout.swift), then quits.
/// APP_SNAPSHOT_PAGES=panel-tasks limits the pages.
enum Snapshot {
    /// Page names from docs/STORIES.md ("Screens:"), plus the icon itself.
    static let pages = ["panel-tasks", "panel-tasks-empty", "panel-tasks-deep", "panel-tasks-search", "panel-tasks-done", "panel-edit", "panel-edit-project",
                        "panel-tasks-long", "panel-edit-long", "panel-tasks-due",
                        "panel-footer-menu", "panel-menu", "panel-menu-task", "panel-shortcuts", "panel-icon-hidden", "status-item"] + historyPages

    static func runIfRequested(delegate: AppDelegate) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["APP_SNAPSHOT"], !dir.isEmpty else { return }
        // Snapshots never run against the real database.
        guard Store.isOverridden else {
            print("SNAPSHOT refused: set APP_STORE to a test file")
            NSApp.terminate(nil)
            return
        }
        let only = env["APP_SNAPSHOT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
        Task {
            // A sleeping display gives screencapture nothing. Declaring user
            // activity wakes it; the assertion keeps it on until the run quits.
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("Snapshots" as CFString, kIOPMUserActiveLocal, &activity)
            var awake: IOPMAssertionID = 0
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), "Snapshots" as CFString, &awake)
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? await Task.sleep(for: .seconds(1.5))
            let controller = delegate.panel!
            let status = delegate.statusItem!
            for mode in ["light", "dark"] {
                NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                for page in pages where only?.contains(page) ?? true {
                    switch page {
                    case "status-item":
                        controller.close()
                        try? await Task.sleep(for: .seconds(0.3))
                        captureIcon(status, appearance: NSApp.appearance, to: "\(dir)/\(page)-\(mode).png")
                        // tools/snap.sh captures the real menu bar around the icon from outside the sandbox.
                        if mode == "light" { await handOffMenuBarCapture(status, dir: dir) }
                    default:
                        await showPanel(page, delegate: delegate, to: "\(dir)/\(page)-\(mode).png")
                    }
                }
                // SettingsSnapshot.swift
                for page in settingsPages where only?.contains(page) ?? true {
                    await showSettings(page, delegate: delegate, to: "\(dir)/\(page)-\(mode).png")
                }
            }
            controller.close()
            print("SNAPSHOT done \(dir)")
            NSApp.terminate(nil)
        }
    }

    /// Opens the panel in the state a page shows, captures it, and puts the
    /// state back, so every page starts from the same seeded list.
    private static func showPanel(_ page: String, delegate: AppDelegate, to path: String) async {
        let controller = delegate.panel!
        let tasks = delegate.tasks
        let real = tasks.store
        if page == "panel-tasks-empty", let empty = try? BarlistSchema.container() {
            emptyContainer = empty
            tasks.use(TaskStore(context: empty.mainContext))
        }
        controller.close()
        // S-030: the shortcut with the icon hidden opens the panel at the top right, with the hint.
        controller.show(below: page == "panel-icon-hidden" ? nil : delegate.statusItem.anchor)
        try? await Task.sleep(for: .seconds(0.4))
        func project(_ title: String) -> TreeItem? {
            tasks.tree.projects.values.first { $0.title == title }.map { .project($0.uid) }
        }
        let work = project("Работа")
        switch page {
        case "panel-tasks":
            // S-004: the second task was just done and waits out its grace period.
            tasks.grace = .seconds(3_600)
            if tasks.rows.count > 1 { tasks.toggleComplete(tasks.rows[1].uid) }
            // S-010, S-013: Работа is open and Сайт selected, so the field names it.
            if let work { tasks.setExpanded(work, true) }
            tasks.select(project("Сайт"))
        case "panel-tasks-deep":
            // S-010, S-014: «Входящие» closed, Работа open five levels down (⌥→).
            tasks.setExpanded(.inbox, false)
            if let work { tasks.setExpanded(work, true, subtree: true) }
            if let deep = tasks.tree.tasks.values.first(where: { $0.title.hasPrefix("Сделать вариант") }) {
                tasks.select(task: deep.uid)
            }
        case "panel-tasks-search":
            // S-032: ⌘F, «икон» typed: Иконки with all inside it, and the task about icons, under their projects.
            tasks.beginSearch()
            tasks.searchQuery = "икон"
            try? await Task.sleep(for: .seconds(0.2))
            tasks.searchField?.stringValue = "икон"
        case "panel-tasks-done":
            // S-043 «Никогда»: two tasks done, at the bottom of «Входящие», «Убрать выполненные» in the menu.
            CompletedTasks.shared.mode = .never
            doneForShot = tasks.rows.prefix(2).map(\.uid)
            for uid in doneForShot { tasks.toggleComplete(uid) }
            tasks.endGracePeriods()
        case "panel-shortcuts":
            // S-033: ⌘/ on «Задачи».
            tasks.showShortcuts()
        case "panel-edit":
            if let first = tasks.rows.first { tasks.select(task: first.uid); tasks.beginRename(task: first.uid) }
        case "panel-edit-project":
            // S-011, S-012: a new subproject in Работа, its name ready to type.
            tasks.setExpanded(.inbox, false)
            if case .project(let uid)? = work { tasks.newSubproject(in: uid) }
        case "panel-tasks-long":
            // S-053: the long task in 2 lines with "…", another long one selected and whole.
            if let read = tasks.rows.first(where: { $0.title.hasPrefix("Прочитать статью") }) { tasks.select(task: read.uid) }
        case "panel-edit-long":
            // S-053: renaming the long task shows all of it, wrapped.
            if let long = tasks.rows.first(where: { $0.title == SeedData.longExample }) {
                tasks.select(task: long.uid)
                tasks.beginRename(task: long.uid)
            }
        case "panel-tasks-due":
            // S-060 to S-062: due dates past, today, this year and next; the 20 December call with its phone.
            if let next = tasks.rows.first(where: { $0.title == "Записаться к стоматологу" }) { tasks.select(task: next.uid) }
            // S-062: a number was just clicked; the copy goes to a scratch pasteboard, not the clipboard.
            let scratch = NSPasteboard(name: NSPasteboard.Name("com.anton.barlist.snapshot"))
            tasks.pasteboard = scratch
            tasks.copyPhone("8 (926) 426-55-55")
            tasks.pasteboard = .general
            scratch.releaseGlobally()
        case "panel-menu":
            tasks.select(work)
        case "panel-menu-task":
            // S-051: a task's menu, every item with its shortcut.
            if let first = tasks.rows.first { tasks.select(task: first.uid) }
        default: showHistory(page, tasks: tasks)
        }
        try? await Task.sleep(for: .seconds(0.6))
        switch page {
        case "panel-footer-menu": captureWithMenu(controller.panel, to: path)
        case "panel-menu": captureWithContextMenu(on: work, in: controller.panel, tasks: tasks, to: path)
        case "panel-menu-task": captureWithContextMenu(on: tasks.selection, in: controller.panel, tasks: tasks, to: path)
        case "panel-history-clear": captureRegion(around: controller.panel, to: path)
        default: capture(to: path, window: controller.panel)
        }
        switch page {
        case "panel-tasks":
            tasks.undo()
            tasks.grace = .seconds(2)
            if let work { tasks.setExpanded(work, false) }
        case "panel-tasks-deep":
            tasks.setExpanded(.inbox, true)
            if let work { tasks.setExpanded(work, false, subtree: true) }
        case "panel-tasks-search": tasks.endSearch(focus: false)
        case "panel-shortcuts": tasks.hideShortcuts()
        case "panel-tasks-done":
            for _ in doneForShot { tasks.undo() }
            CompletedTasks.shared.mode = .afterDelay
        case "panel-edit", "panel-edit-long": tasks.cancelRename()
        case "panel-edit-project":
            tasks.cancelRename()
            tasks.setExpanded(.inbox, true)
            if let work { tasks.setExpanded(work, false) }
        case "panel-tasks-empty": tasks.use(real)
        default: hideHistory(page, tasks: tasks)
        }
        controller.close()
    }

    private static var emptyContainer: ModelContainer?
    private static var doneForShot: [UUID] = []
    private static var openMenu: NSMenu?

    /// Opens the "…" menu and captures the panel with the menu over it,
    /// from a timer that runs while the menu tracks.
    private static func captureWithMenu(_ panel: NSWindow, to path: String) {
        guard let button = panel.contentView.flatMap({ findMenuButton(in: $0) }) else {
            print("SNAPSHOT no menu button for \(path)")
            return
        }
        FooterMenuButton.MenuButton.onMenuOpen = { menu in
            openMenu = menu
            let timer = Timer(timeInterval: 0.5, repeats: false) { _ in
                MainActor.assumeIsolated {
                    captureRegion(around: panel, to: path)
                    openMenu?.cancelTracking()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
        }
        button.performClick(nil)
        FooterMenuButton.MenuButton.onMenuOpen = nil
        openMenu = nil
    }

    /// Right-click on a row: its context menu (S-012), captured over the panel.
    private static func captureWithContextMenu(on item: TreeItem?, in panel: NSWindow, tasks: TaskListController, to path: String) {
        guard let outline = panel.contentView.flatMap({ findOutline(in: $0) }),
              let row = (0..<outline.numberOfRows).first(where: { (outline.item(atRow: $0) as? TreeNode)?.item == item }),
              let menu = outline.menuProvider?(row) else {
            print("SNAPSHOT no row menu for \(path)")
            return
        }
        openMenu = menu
        let timer = Timer(timeInterval: 0.5, repeats: false) { _ in
            MainActor.assumeIsolated {
                captureRegion(around: panel, to: path)
                openMenu?.cancelTracking()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        let rect = outline.rect(ofRow: row)
        defer { openMenu = nil }
        menu.popUp(positioning: nil, at: NSPoint(x: rect.minX + 120, y: rect.maxY), in: outline)
    }

    static func findOutline(in view: NSView) -> TreeOutlineView? {
        if let outline = view as? TreeOutlineView { return outline }
        return view.subviews.lazy.compactMap { findOutline(in: $0) }.first
    }

    private static func findMenuButton(in view: NSView) -> FooterMenuButton.MenuButton? {
        if let button = view as? FooterMenuButton.MenuButton { return button }
        return view.subviews.lazy.compactMap { findMenuButton(in: $0) }.first
    }

    /// The panel's rect on screen, menu included: the menu opens inside the
    /// panel, so the shot shows no other app.
    static func captureRegion(around panel: NSWindow, to path: String) {
        guard let main = NSScreen.screens.first else { return }
        let rect = CGRect(x: panel.frame.minX, y: main.frame.maxY - panel.frame.maxY,
                          width: panel.frame.width, height: panel.frame.height)
        GridProbes.shared.write(to: path.replacingOccurrences(of: ".png", with: "-layout.json"), window: panel.contentView?.bounds.size ?? .zero)
        let shot = Process()
        shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        shot.arguments = ["-x", "-R", "\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height))", path]
        try? shot.run()
        shot.waitUntilExit()
        print(FileManager.default.fileExists(atPath: path) ? "SNAPSHOT \(path) (panel and menu)" : "SNAPSHOT \(path) failed")
    }

    /// The status item's own image, drawn the way the menu bar draws a
    /// template image: in the label color of a light or dark menu bar, on a
    /// fixed stand-in background. Proves the glyph and its template flag in
    /// both looks; status-item-menubar.png shows the real menu bar.
    private static func captureIcon(_ status: StatusItemController, appearance: NSAppearance?, to path: String) {
        guard let symbol = status.item.button?.image, symbol.isTemplate else {
            print("SNAPSHOT \(path) skipped: the icon is not a template image")
            return
        }
        let dark = appearance?.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let size = NSSize(width: 44, height: 24)
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(white: dark ? 0.15 : 0.93, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        let glyph = symbol.size
        let rect = NSRect(x: (size.width - glyph.width) / 2, y: (size.height - glyph.height) / 2, width: glyph.width, height: glyph.height)
        // A template image is a mask: fill it with the menu bar's text color.
        let tinted = NSImage(size: glyph, flipped: false) { bounds in
            symbol.draw(in: bounds)
            (dark ? NSColor.white : NSColor.black).withAlphaComponent(0.85).set()
            bounds.fill(using: .sourceIn)
            return true
        }
        tinted.draw(in: rect)
        NSGraphicsContext.restoreGraphicsState()
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) (template icon on a menu bar stand-in)")
        }
    }

    /// Writes the icon's rect in screencapture coordinates (top left of the
    /// main display) to status-item.rect and waits while the script captures it.
    private static func handOffMenuBarCapture(_ status: StatusItemController, dir: String) async {
        guard let main = NSScreen.screens.first else { return }
        let anchor = status.anchor.insetBy(dx: -40, dy: 0)
        let rect = "\(Int(anchor.minX)),\(Int(main.frame.maxY - anchor.maxY)),\(Int(anchor.width)),\(Int(anchor.height))"
        try? rect.write(toFile: "\(dir)/status-item.rect", atomically: true, encoding: .utf8)
        try? await Task.sleep(for: .seconds(2))
    }

    /// Captures the real window with screencapture, so materials look exactly
    /// as on screen. Without Screen Recording permission (or inside the
    /// sandbox) that fails, and it falls back to drawing the view hierarchy,
    /// which leaves materials blank.
    static func capture(to path: String, window: NSWindow?) {
        guard let window else {
            print("SNAPSHOT no window for \(path)")
            return
        }
        let size = window.contentView?.bounds.size ?? .zero
        GridProbes.shared.write(to: path.replacingOccurrences(of: ".png", with: "-layout.json"), window: size)
        try? FileManager.default.removeItem(atPath: path)
        for _ in 1...3 {
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l", String(window.windowNumber), path]
            try? shot.run()
            shot.waitUntilExit()
            if FileManager.default.fileExists(atPath: path) {
                print("SNAPSHOT \(path)")
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) (fallback: screencapture failed, materials are blank)")
        }
    }
}
