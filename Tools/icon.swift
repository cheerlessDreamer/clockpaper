// Draws the app icon at every size macOS asks for, into the .iconset folder given.
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let page = NSColor(srgbRed: 0x14 / 255, green: 0x14 / 255, blue: 0x13 / 255, alpha: 1)
let edge = NSColor(srgbRed: 0x2b / 255, green: 0x2b / 255, blue: 0x29 / 255, alpha: 1)
let print = NSColor(srgbRed: 0xf4 / 255, green: 0xf4 / 255, blue: 0xf1 / 255, alpha: 1)
let yellow = NSColor(srgbRed: 0xf6 / 255, green: 0xb4 / 255, blue: 0x0e / 255, alpha: 1)

func draw(pixels: Int) -> NSBitmapImageRep {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

    // Apple's icon grid: an 824 rounded square on a 1024 canvas, with a soft shadow.
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10 * CGFloat(pixels) / 1024), blur: 20 * CGFloat(pixels) / 1024,
                      color: NSColor.black.withAlphaComponent(0.35).cgColor)
    context.addPath(tile)
    context.setFillColor(page.cgColor)
    context.fillPath()
    context.restoreGState()
    context.addPath(tile)
    context.setStrokeColor(edge.cgColor)
    context.setLineWidth(4)
    context.strokePath()

    context.translateBy(x: 512, y: 512)
    let small = pixels <= 64    // fewer, bolder marks where there are few pixels
    func bar(angle: CGFloat, from: CGFloat, to: CGFloat, width: CGFloat, color: NSColor, round: Bool = false) {
        context.saveGState()
        context.rotate(by: -angle * .pi / 180)
        context.setFillColor(color.cgColor)
        let rect = CGRect(x: -width / 2, y: from, width: width, height: to - from)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: round ? width / 2 : 0, cornerHeight: round ? width / 2 : 0, transform: nil))
        context.fillPath()
        context.restoreGState()
    }
    context.setStrokeColor(print.cgColor)
    context.setLineWidth(small ? 28 : 8)
    context.strokeEllipse(in: CGRect(x: -330, y: -330, width: 660, height: 660))
    for i in 0..<60 where !small || i % 15 == 0 {
        let hour = i % 5 == 0
        bar(angle: CGFloat(i) * 6, from: hour ? 222 : 256, to: 284, width: small ? 40 : (hour ? 18 : 7), color: print)
    }
    bar(angle: 304.8, from: 0, to: 172, width: small ? 56 : 32, color: print)
    bar(angle: 57.6, from: 0, to: 262, width: small ? 46 : 24, color: print)
    bar(angle: 216, from: 0, to: 276, width: small ? 26 : 9, color: yellow)
    bar(angle: 36, from: 0, to: 80, width: small ? 56 : 38, color: yellow, round: true)
    context.setFillColor(yellow.cgColor)
    context.fillEllipse(in: CGRect(x: -36, y: -36, width: 72, height: 72))
    NSGraphicsContext.current!.flushGraphics()
    return bitmap
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try! draw(pixels: size * scale).representation(using: .png, properties: [:])!
            .write(to: folder.appendingPathComponent(name))
    }
}
