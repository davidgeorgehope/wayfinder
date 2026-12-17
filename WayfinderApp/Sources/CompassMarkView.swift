import AppKit

/// Wayfinder's mark: a teal compass with an amber needle. Not a folder, not a face.
final class CompassMarkView: NSView {
    override var intrinsicContentSize: NSSize { NSSize(width: 72, height: 72) }
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let bounds = self.bounds.insetBy(dx: 1, dy: 1)
        let disc = NSBezierPath(ovalIn: bounds)
        NSColor(srgbRed: 0.078, green: 0.302, blue: 0.322, alpha: 1).setFill()
        disc.fill()

        let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 5, dy: 5))
        ring.lineWidth = 1.5
        NSColor(srgbRed: 0.941, green: 0.706, blue: 0.161, alpha: 0.9).setStroke()
        ring.stroke()

        let center = NSPoint(x: bounds.midX, y: bounds.midY)
        let north = NSBezierPath()
        north.move(to: NSPoint(x: center.x, y: bounds.maxY - 12))
        north.line(to: NSPoint(x: center.x + 9, y: center.y))
        north.line(to: NSPoint(x: center.x, y: center.y + 7))
        north.line(to: NSPoint(x: center.x - 9, y: center.y))
        north.close()
        NSColor(srgbRed: 0.949, green: 0.722, blue: 0.188, alpha: 1).setFill()
        north.fill()

        let south = NSBezierPath()
        south.move(to: NSPoint(x: center.x, y: bounds.minY + 12))
        south.line(to: NSPoint(x: center.x + 9, y: center.y))
        south.line(to: NSPoint(x: center.x, y: center.y - 7))
        south.line(to: NSPoint(x: center.x - 9, y: center.y))
        south.close()
        NSColor(srgbRed: 0.886, green: 0.933, blue: 0.925, alpha: 1).setFill()
        south.fill()

        NSColor(srgbRed: 0.96, green: 0.97, blue: 0.96, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: center.x - 3.5, y: center.y - 3.5, width: 7, height: 7)).fill()
    }
}
