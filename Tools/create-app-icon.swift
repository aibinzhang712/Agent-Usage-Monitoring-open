import AppKit

// Render the existing vector mark; no external imaging tools or network are used.
let vectorURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let svg = try String(contentsOf: vectorURL, encoding: .utf8).replacingOccurrences(of: "#0D0D0D", with: "#F4F4F6")
guard let mark = NSImage(data: Data(svg.utf8)) else { fatalError("Cannot render bundled SVG") }
try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let image = NSImage(size: NSSize(width: pixels, height: pixels))
        image.lockFocus()
        let side = CGFloat(pixels)
        let tile = NSRect(x: side * 0.06, y: side * 0.06, width: side * 0.88, height: side * 0.88)
        NSColor(calibratedRed: 0.12, green: 0.13, blue: 0.16, alpha: 1).setFill()
        NSBezierPath(roundedRect: tile, xRadius: side * 0.20, yRadius: side * 0.20).fill()
        mark.draw(in: NSRect(x: side * 0.20, y: side * 0.20, width: side * 0.60, height: side * 0.60))
        NSColor(calibratedRed: 0.68, green: 0.56, blue: 1, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: side * 0.72, y: side * 0.72, width: side * 0.10, height: side * 0.10)).fill()
        image.unlockFocus()
        let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
        // lockFocus can inherit Retina scaling, so render to exact iconset dimensions.
        let final = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: final)
        NSImage(size: image.size, flipped: false) { rect in bitmap.draw(in: rect); return true }
            .draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try final.representation(using: .png, properties: [:])!.write(to: outputURL.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
