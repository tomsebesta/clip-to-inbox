import AppKit

enum Icon {
    /// Speech bubble with an arrow pointing down: text from a chat drops into a folder.
    /// Template image, so macOS tints it for light and dark menu bars.
    static let idle: NSImage = {
        let s: CGFloat = 18
        let img = NSImage(size: NSSize(width: s, height: s), flipped: true) { _ in
            let k = s / 18
            NSColor.black.setStroke()
            let bubble = NSBezierPath(roundedRect: NSRect(x: 1.5 * k, y: 2 * k, width: 15 * k, height: 11 * k),
                                      xRadius: 3.5 * k, yRadius: 3.5 * k)
            bubble.lineWidth = 1.5 * k
            bubble.stroke()

            let tail = NSBezierPath()
            tail.move(to: NSPoint(x: 4.5 * k, y: 12.6 * k))
            tail.line(to: NSPoint(x: 3.5 * k, y: 16.5 * k))
            tail.line(to: NSPoint(x: 8 * k, y: 12.6 * k))
            tail.lineWidth = 1.5 * k
            tail.lineJoinStyle = .round
            tail.stroke()

            let arrow = NSBezierPath()
            arrow.move(to: NSPoint(x: 9 * k, y: 4.5 * k))
            arrow.line(to: NSPoint(x: 9 * k, y: 10 * k))
            arrow.move(to: NSPoint(x: 6.3 * k, y: 7.6 * k))
            arrow.line(to: NSPoint(x: 9 * k, y: 10.3 * k))
            arrow.line(to: NSPoint(x: 11.7 * k, y: 7.6 * k))
            arrow.lineWidth = 1.6 * k
            arrow.lineCapStyle = .round
            arrow.lineJoinStyle = .round
            arrow.stroke()
            return true
        }
        img.isTemplate = true
        return img
    }()

    static let success = symbol("checkmark.circle", description: "Saved")
    static let failure = symbol("exclamationmark.triangle", description: "Not saved")

    private static func symbol(_ name: String, description: String) -> NSImage {
        let img = NSImage(systemSymbolName: name, accessibilityDescription: description) ?? idle
        img.isTemplate = true
        return img
    }
}
