// Draws the app icon: swift scripts/make-icon.swift OUTPUT.iconset
import AppKit

let folder = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)

    let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(
        starting: NSColor(srgbRed: 0.10, green: 0.62, blue: 0.50, alpha: 1),
        ending: NSColor(srgbRed: 0.03, green: 0.36, blue: 0.36, alpha: 1)
    )!.draw(in: plate, angle: -90)

    // Two lines of text, and a third one that ends in a check mark.
    NSColor.white.withAlphaComponent(0.55).setFill()
    for (y, width) in [(676, 480), (532, 480), (388, 170)] {
        NSBezierPath(roundedRect: NSRect(x: 272, y: y, width: width, height: 60), xRadius: 30, yRadius: 30).fill()
    }
    let check = NSBezierPath()
    check.move(to: NSPoint(x: 500, y: 372))
    check.line(to: NSPoint(x: 592, y: 280))
    check.line(to: NSPoint(x: 772, y: 460))
    check.lineWidth = 78
    check.lineCapStyle = .round
    check.lineJoinStyle = .round
    NSColor.white.setStroke()
    check.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: folder.appending(path: "icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: folder.appending(path: "icon_\(size)x\(size)@2x.png"))
}
