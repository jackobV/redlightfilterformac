// Generates Resources/AppIcon.icns and docs/icon.png.
// Usage: swiftc scripts/make-icon.swift -o /tmp/make-icon && /tmp/make-icon
import AppKit

func drawIcon(size: CGFloat) -> NSBitmapImageRep {
    let px = Int(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: s, y: s)

    // macOS icon grid: 824pt rounded square centered in 1024.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)

    // Drop shadow
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = 28
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.set()
    NSColor.black.setFill()
    tilePath.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Background: deep night gradient
    NSGraphicsContext.saveGraphicsState()
    tilePath.addClip()
    NSGradient(colors: [NSColor(red: 0.16, green: 0.03, blue: 0.05, alpha: 1),
                        NSColor(red: 0.03, green: 0.01, blue: 0.02, alpha: 1)])!
        .draw(in: tile, angle: -90)

    // Soft red glow behind the moon
    NSGradient(colors: [NSColor(red: 1, green: 0.15, blue: 0.1, alpha: 0.35),
                        NSColor(red: 1, green: 0.1, blue: 0.1, alpha: 0)])!
        .draw(fromCenter: NSPoint(x: 512, y: 512), radius: 0,
              toCenter: NSPoint(x: 512, y: 512), radius: 420, options: [])

    // Crescent moon = disc minus an offset disc, drawn in a transparency layer
    // so the glow follows the crescent's shape.
    let moonRect = CGRect(x: 512 - 250, y: 512 - 250, width: 500, height: 500)
    let biteRect = CGRect(x: 512 - 250 + 150, y: 512 - 250 + 110, width: 470, height: 470)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 70, color: NSColor(red: 1, green: 0.1, blue: 0.05, alpha: 0.85).cgColor)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(ovalIn: moonRect).addClip()
    NSGradient(colors: [NSColor(red: 1.0, green: 0.36, blue: 0.27, alpha: 1),
                        NSColor(red: 0.78, green: 0.04, blue: 0.10, alpha: 1)])!
        .draw(in: moonRect, angle: -60)
    NSGraphicsContext.restoreGraphicsState()
    ctx.setBlendMode(.destinationOut)
    ctx.fillEllipse(in: biteRect)
    ctx.endTransparencyLayer()
    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let rep = drawIcon(size: CGFloat(base * scale))
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! rep.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
}
try! drawIcon(size: 256).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: "docs/icon.png"))

let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try! p.run()
p.waitUntilExit()
print(p.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns and docs/icon.png" : "iconutil failed")
