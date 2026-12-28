import AppKit
// Usage: swift make-icon.swift <output.iconset>
let folder = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for (points, scale) in [16, 32, 128, 256, 512].flatMap({ p in [(p, 1), (p, 2)] }) {
    let px = points * scale, s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let tile = NSBezierPath(roundedRect: NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8), xRadius: s * 0.18, yRadius: s * 0.18)
    NSGradient(starting: NSColor(srgbRed: 0.10, green: 0.45, blue: 0.55, alpha: 1), ending: NSColor(srgbRed: 0.05, green: 0.22, blue: 0.34, alpha: 1))!.draw(in: tile, angle: -90)
    NSColor.white.set()
    let arrow = NSBezierPath()
    arrow.lineWidth = s * 0.07; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
    arrow.move(to: NSPoint(x: s * 0.5, y: s * 0.72)); arrow.line(to: NSPoint(x: s * 0.5, y: s * 0.42))
    arrow.move(to: NSPoint(x: s * 0.36, y: s * 0.54)); arrow.line(to: NSPoint(x: s * 0.5, y: s * 0.40)); arrow.line(to: NSPoint(x: s * 0.64, y: s * 0.54))
    arrow.move(to: NSPoint(x: s * 0.32, y: s * 0.28)); arrow.line(to: NSPoint(x: s * 0.68, y: s * 0.28))
    arrow.stroke()
    try rep.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}
