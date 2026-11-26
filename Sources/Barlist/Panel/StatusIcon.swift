import AppKit

/// The Barlist glyph in the menu bar: the app icon's picture, a bar with a
/// panel hanging under it and a check in the panel. Our own drawing, so the
/// menu bar and the app icon match. A template image: the menu bar colors it
/// for light, dark, and the highlight while the panel is open. Lines sit on
/// the 2x pixel grid and are as heavy as the system's menu bar symbols.
enum StatusIcon {
    static let size = NSSize(width: 18, height: 18) // grid: ok glyph canvas, the menu bar symbol size

    static func image() -> NSImage {
        let image = NSImage(size: size, flipped: true) { _ in
            // A template image keeps only the alpha; the menu bar picks the color.
            NSColor.black.set()

            // The menu bar.
            NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1.5, width: 15, height: 2), xRadius: 1, yRadius: 1).fill() // grid: ok glyph drawing on the 2x pixel grid

            // The panel.
            let panel = NSBezierPath(roundedRect: NSRect(x: 3.75, y: 6.25, width: 10.5, height: 10), xRadius: 2.75, yRadius: 2.75) // grid: ok glyph drawing on the 2x pixel grid
            panel.lineWidth = 1.5
            panel.stroke()

            // The check.
            let check = NSBezierPath()
            check.move(to: NSPoint(x: 6.5, y: 11.4))
            check.line(to: NSPoint(x: 8.3, y: 13.2))
            check.line(to: NSPoint(x: 11.6, y: 9.4))
            check.lineWidth = 1.5
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            check.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Barlist"
        return image
    }
}
