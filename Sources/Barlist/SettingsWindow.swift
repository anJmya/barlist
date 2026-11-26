import AppKit
import SwiftUI

/// Brings the Settings window in front of whatever app is active (S-040).
///
/// Barlist is an accessory app (LSUIElement): it is never the active app
/// until it asks, and since macOS 14 activation is cooperative, so
/// `NSApp.activate()` alone can leave the window behind the app in front.
/// `orderFrontRegardless()` puts the window on top even then, and
/// `makeKeyAndOrderFront` gives it the keyboard once activation lands.
/// A temporary `.regular` activation policy is not needed for that, and it
/// would flash a Dock icon and an empty menu bar, so Barlist stays `.accessory`.
enum SettingsWindow {
    /// The Settings window, once SwiftUI has made it. `SettingsView` reports it.
    private(set) static weak var current: NSWindow?
    private static var closeObserver: NSObjectProtocol?

    /// Opens Settings through SwiftUI's own action and brings the window forward.
    static func open(_ openSettings: OpenSettingsAction) {
        NSApp.activate()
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

    static func bringForward(_ window: NSWindow) {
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
        if NSApp.isActive && others.isEmpty { NSApp.deactivate() }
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
