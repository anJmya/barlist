import AppKit
import SwiftUI

/// Brings the Settings window in front of whatever app is active (S-040).
///
/// Barlist is an accessory app (LSUIElement) whose panel never activates it,
/// so another app is still the active one when «Настройки…» or ⌘, runs.
/// Since macOS 14 activation is cooperative: `NSApp.activate()` is only a
/// request, and macOS declined it (the self-test saw Barlist stay inactive
/// and the window never key, even after 5 s). `activate(from:)` names the
/// app that is active right now as the one handing over, which macOS honors,
/// so the window comes up key in front, with no Dock icon and no temporary
/// `.regular` policy. On close the keyboard goes back to that app the same way.
enum SettingsWindow {
    /// The Settings window, once SwiftUI has made it. `SettingsView` reports it.
    private(set) static weak var current: NSWindow?
    private static var closeObserver: NSObjectProtocol?
    /// The app that was active before Settings opened; it gets the keyboard back on close.
    private static var previous: NSRunningApplication?

    /// Opens Settings through SwiftUI's own action and brings the window forward.
    static func open(_ openSettings: OpenSettingsAction) {
        activate()
        openSettings()
        Task {
            // SwiftUI makes the window on the next turns of the run loop.
            for _ in 0..<40 {
                if let window = current, window.isVisible {
                    bringForward(window)
                    return
                }
                try? await Task.sleep(for: .milliseconds(25))
            }
        }
    }

    /// Makes Barlist the active app, taking over from the app in front.
    private static func activate() {
        let me = NSRunningApplication.current
        guard let front = NSWorkspace.shared.frontmostApplication, front != me else {
            NSApp.activate()
            return
        }
        previous = front
        if !me.activate(from: front) { NSApp.activate() }
    }

    static func bringForward(_ window: NSWindow) {
        // Right after Settings closed, the app list can still name Barlist as
        // the front app, and the first request went nowhere. Ask once more.
        if !NSApp.isActive { activate() }
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    /// Called by `SettingsView` when its window appears.
    fileprivate static func attach(_ window: NSWindow) {
        guard window !== current else { return }
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        current = window
        closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated { didClose() }
        }
    }

    /// With Settings closed Barlist has no window left: give the keyboard
    /// back to the app that was in front, as a menu bar app should.
    private static func didClose() {
        let others = NSApp.windows.filter { $0.isVisible && $0 !== current && $0.level == .normal }
        defer { previous = nil }
        guard NSApp.isActive, others.isEmpty else { return }
        // Cooperative activation again: Barlist is active, so it can hand over.
        if let previous, !previous.isTerminated, previous.activate(from: .current) { return }
        NSApp.deactivate()
    }
}

extension View {
    /// Tells `SettingsWindow` which window this view lives in.
    func reportsSettingsWindow() -> some View {
        background(SettingsWindowReader())
    }
}

private struct SettingsWindowReader: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ probe: Probe, context: Context) {}

    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { SettingsWindow.attach(window) }
        }
    }
}
