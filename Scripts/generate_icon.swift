// Draws the App Control Center app icon (a shelf of app tiles) and writes an .iconset.
// Usage: swift Scripts/generate_icon.swift <output.iconset>
import AppKit

func draw(size s: CGFloat) -> Data? {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(s), pixelsHigh: Int(s), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let inset = s * 0.09
    let rect = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let bg = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.225, yRadius: rect.width * 0.225)
    NSGradient(colors: [NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.30, alpha: 1),
                        NSColor(calibratedRed: 0.33, green: 0.30, blue: 0.62, alpha: 1)])!.draw(in: bg, angle: 90)

    let colors: [NSColor] = [
        .systemPink, .systemOrange, .systemYellow,
        .systemGreen, .systemTeal, .systemBlue,
        .systemPurple, .systemRed, .systemIndigo,
    ]
    let grid = rect.width * 0.62
    let gap = grid * 0.09
    let tile = (grid - 2 * gap) / 3
    let ox = rect.midX - grid / 2
    let oy = rect.midY - grid / 2 + rect.height * 0.04
    for row in 0..<3 {
        for col in 0..<3 {
            let r = NSRect(x: ox + CGFloat(col) * (tile + gap), y: oy + CGFloat(2 - row) * (tile + gap), width: tile, height: tile)
            let p = NSBezierPath(roundedRect: r, xRadius: tile * 0.26, yRadius: tile * 0.26)
            colors[row * 3 + col].setFill()
            p.fill()
        }
    }
    // the shelf
    let shelf = NSRect(x: rect.minX + rect.width * 0.12, y: oy - rect.height * 0.085, width: rect.width * 0.76, height: rect.height * 0.035)
    NSColor.white.withAlphaComponent(0.85).setFill()
    NSBezierPath(roundedRect: shelf, xRadius: shelf.height / 2, yRadius: shelf.height / 2).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! draw(size: CGFloat(base * scale))!.write(to: out.appendingPathComponent(name))
    }
}
