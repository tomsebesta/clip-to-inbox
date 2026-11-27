import AppKit

enum Icon {
    /// Claw (pincer) with open tips: it grabs what you copied.
    /// Template image, so macOS tints it for light and dark menu bars.
    /// Three parts are filled separately (upper finger, lower finger, palm), otherwise holes appear.
    static let idle: NSImage = {
        let s: CGFloat = 18
        let img = NSImage(size: NSSize(width: s, height: s), flipped: true) { _ in
            let k = s / 18
            let o: CGFloat = 1.2  // how far the tips are apart
            func P(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x * k, y: y * k) }
            NSColor.black.setFill()
            let p = NSBezierPath()
            // upper finger (longer, curved down)
            p.move(to: P(3.2, 9.0))
            p.curve(to: P(16.6, 7.2 - o), controlPoint1: P(4.2, 2.6), controlPoint2: P(13.2, 0.6 - o))
            p.curve(to: P(8.4, 9.4), controlPoint1: P(14.6, 4.6 - o), controlPoint2: P(10.6, 6.2))
            p.close()
            p.fill(); p.removeAllPoints()
            // lower finger (shorter, curved up)
            p.move(to: P(4.6, 15.2))
            p.curve(to: P(15.6, 10.2 + o), controlPoint1: P(9.0, 16.8), controlPoint2: P(14.4, 14.6 + o))
            p.curve(to: P(8.8, 10.6), controlPoint1: P(14.0, 11.2 + o), controlPoint2: P(11.2, 11.6))
            p.close()
            p.fill(); p.removeAllPoints()
            // palm
            p.appendOval(in: NSRect(x: 2.4 * k, y: 8.0 * k, width: 7.4 * k, height: 7.6 * k))
            p.windingRule = .nonZero
            p.fill(); p.removeAllPoints()
            // stub of the hand: short knuckle pointing down-left from the palm
            p.move(to: P(4.4, 13.6))
            p.line(to: P(2.9, 15.6))
            p.lineWidth = 3.0 * k
            p.lineCapStyle = .round
            p.stroke()
            return true
        }
        img.isTemplate = true
        return img
    }()

    static let success = symbol("checkmark.circle", description: "Saved")
    static let failure = symbol("exclamationmark.triangle", description: "Not saved")
    static let busy = symbol("arrow.down.circle", description: "Downloading images")

    private static func symbol(_ name: String, description: String) -> NSImage {
        let img = NSImage(systemSymbolName: name, accessibilityDescription: description) ?? idle
        img.isTemplate = true
        return img
    }
}
