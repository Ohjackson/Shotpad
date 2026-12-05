#!/usr/bin/env swift
// Draws the app icon and writes Resources/AppIcon.icns and docs/icon.png.
// Usage: swift scripts/make-icon.swift   (run from the repo root)
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func roundedRect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
}

/// Drawn on a 1024pt canvas (macOS icon grid: 824pt body, 100pt margin for the shadow),
/// in the same frame as Quotepad's icon: a colored body with a cream card on it.
func drawIcon() {
    // Body: teal with the standard drop shadow.
    let body = roundedRect(100, 100, 824, 824, 185)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = color(0x000000, 0.28)
    shadow.shadowBlurRadius = 28
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.set()
    color(0x26A69A).setFill()
    body.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: color(0x34BAAD), ending: color(0x1F9286))!.draw(in: body, angle: -90)

    // Card with a 2×2 grid of thumbnails.
    let card = NSRect(x: 292, y: 322, width: 440, height: 380)
    NSGraphicsContext.saveGraphicsState()
    let cardShadow = NSShadow()
    cardShadow.shadowColor = color(0x0B4A44, 0.32)
    cardShadow.shadowBlurRadius = 20
    cardShadow.shadowOffset = NSSize(width: 0, height: -8)
    cardShadow.set()
    color(0xFDFCF8).setFill()
    roundedRect(card.minX, card.minY, card.width, card.height, 40).fill()
    NSGraphicsContext.restoreGraphicsState()

    let padding: CGFloat = 40, gap: CGFloat = 28
    let cellWidth = (card.width - padding * 2 - gap) / 2
    let cellHeight = (card.height - padding * 2 - gap) / 2
    color(0xDCD6C8).setFill()
    for column in 0..<2 {
        for row in 0..<2 {
            roundedRect(card.minX + padding + CGFloat(column) * (cellWidth + gap),
                        card.minY + padding + CGFloat(row) * (cellHeight + gap), cellWidth, cellHeight, 20).fill()
        }
    }

    // Capture corners around the card.
    let box = card.insetBy(dx: -46, dy: -46)
    let arm: CGFloat = 100
    let corners = NSBezierPath()
    corners.lineWidth = 36
    corners.lineCapStyle = .round
    corners.lineJoinStyle = .round
    for (corner, dx, dy) in [
        (NSPoint(x: box.minX, y: box.maxY), arm, -arm),
        (NSPoint(x: box.maxX, y: box.maxY), -arm, -arm),
        (NSPoint(x: box.minX, y: box.minY), arm, arm),
        (NSPoint(x: box.maxX, y: box.minY), -arm, arm),
    ] {
        corners.move(to: NSPoint(x: corner.x + dx, y: corner.y))
        corners.line(to: corner)
        corners.line(to: NSPoint(x: corner.x, y: corner.y + dy))
    }
    color(0x1E2B2A).setStroke()
    corners.stroke()
}

func png(size: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.imageInterpolation = .high
    let scale = CGFloat(size) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)
    drawIcon()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try png(size: base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try png(size: base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}

try fm.createDirectory(atPath: "Resources", withIntermediateDirectories: true)
try fm.createDirectory(atPath: "docs", withIntermediateDirectories: true)
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fatalError("iconutil failed") }
try png(size: 512).write(to: URL(fileURLWithPath: "docs/icon.png"))
try? fm.removeItem(at: iconset)
print("Wrote Resources/AppIcon.icns and docs/icon.png")
