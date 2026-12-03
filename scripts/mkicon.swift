import AppKit
// Emoji on a coral tile, same grid as the other apps' icons. Usage: swift scripts/mkicon.swift <out.iconset>
let out = CommandLine.arguments[1]
func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let f = CGFloat(px) / 1024
    let shape = NSBezierPath(roundedRect: NSRect(x: 100 * f, y: 100 * f, width: 824 * f, height: 824 * f), xRadius: 186 * f, yRadius: 186 * f)
    NSGradient(starting: NSColor(srgbRed: 1, green: 0.54, blue: 0.42, alpha: 1), ending: NSColor(srgbRed: 0.91, green: 0.22, blue: 0.42, alpha: 1))!.draw(in: shape, angle: -90)
    let s = NSAttributedString(string: "🍜", attributes: [.font: NSFont(name: "Apple Color Emoji", size: CGFloat(px) * 0.58)!])
    let b = s.size()
    s.draw(at: NSPoint(x: (CGFloat(px) - b.width) / 2, y: (CGFloat(px) - b.height) / 2))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for (n, px) in [("16x16",16),("16x16@2x",32),("32x32",32),("32x32@2x",64),("128x128",128),("128x128@2x",256),("256x256",256),("256x256@2x",512),("512x512",512),("512x512@2x",1024)] {
    try! render(px).write(to: URL(fileURLWithPath: "\(out)/icon_\(n).png"))
}
