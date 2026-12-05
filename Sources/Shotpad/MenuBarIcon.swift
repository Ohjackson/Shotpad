import Cocoa

/// The four capture corners from the app icon, as a template image for the menu bar.
enum MenuBarIcon {
    static let image: NSImage = {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            let inset: CGFloat = 2.5
            let arm: CGFloat = 5
            let box = NSRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
            let path = NSBezierPath()
            path.lineWidth = 1.8
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            // Each corner: one arm along x, the corner, one arm along y.
            for (corner, dx, dy) in [
                (NSPoint(x: box.minX, y: box.maxY), arm, -arm),
                (NSPoint(x: box.maxX, y: box.maxY), -arm, -arm),
                (NSPoint(x: box.minX, y: box.minY), arm, arm),
                (NSPoint(x: box.maxX, y: box.minY), -arm, arm),
            ] {
                path.move(to: NSPoint(x: corner.x + dx, y: corner.y))
                path.line(to: corner)
                path.line(to: NSPoint(x: corner.x, y: corner.y + dy))
            }
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Shotpad"
        return image
    }()
}
