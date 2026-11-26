import AppKit
import IOKit.pwr_mgt
import SwiftUI

/// Screenshot mode for agents (tools/snap.sh).
///   APP_STORE=<test store> APP_SNAPSHOT=<dir> Barlist
/// writes <page>-light.png and <page>-dark.png for every page in `pages`,
/// each with a <page>-<mode>-layout.json of the grid probes
/// (tools/check-layout.swift), then quits.
/// APP_SNAPSHOT_PAGES=panel-tasks limits the pages.
enum Snapshot {
    /// Page names from docs/STORIES.md ("Screens:"), plus the icon itself.
    static let pages = ["panel-tasks", "status-item"]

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
                        controller.show(below: status.anchor)
                        try? await Task.sleep(for: .seconds(0.8))
                        capture(to: "\(dir)/\(page)-\(mode).png", window: controller.panel)
                    }
                }
            }
            controller.close()
            print("SNAPSHOT done \(dir)")
            NSApp.terminate(nil)
        }
    }

    /// The status item's own image, drawn the way the menu bar draws a
    /// template image: in the label color of a light or dark menu bar, on a
    /// fixed stand-in background. Proves the symbol and its template flag in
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
    private static func capture(to path: String, window: NSWindow?) {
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
