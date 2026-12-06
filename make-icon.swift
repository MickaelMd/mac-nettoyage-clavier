// make-icon.swift : dessine l'icône de l'app et écrit un dossier .iconset
// Usage : swift make-icon.swift AppIcon.iconset

import AppKit

_ = NSApplication.shared

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func render(pixels: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let u = CGFloat(pixels) / 1024
    let tile = NSRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u)
    let shape = NSBezierPath(roundedRect: tile, xRadius: 185 * u, yRadius: 185 * u)

    // Tuile : léger dégradé neutre et ombre douce
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowOffset = NSSize(width: 0, height: -12 * u)
    shadow.shadowBlurRadius = 24 * u
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
    shadow.set()
    NSColor.white.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(
        starting: NSColor(srgbRed: 0.98, green: 0.98, blue: 0.99, alpha: 1),
        ending: NSColor(srgbRed: 0.89, green: 0.90, blue: 0.92, alpha: 1)
    )?.draw(in: shape, angle: -90)

    // Anneau : piste + arc d'accent
    let center = NSPoint(x: 512 * u, y: 512 * u)
    let radius = 270 * u
    let track = NSBezierPath()
    track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
    track.lineWidth = 36 * u
    NSColor.black.withAlphaComponent(0.08).setStroke()
    track.stroke()

    let arc = NSBezierPath()
    arc.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: -180, clockwise: true)
    arc.lineWidth = 36 * u
    arc.lineCapStyle = .round
    NSColor(srgbRed: 0.04, green: 0.52, blue: 1.0, alpha: 1).setStroke()
    arc.stroke()

    // Glyphe clavier au centre
    let cfg = NSImage.SymbolConfiguration(pointSize: 230 * u, weight: .regular)
    if let base = NSImage(systemSymbolName: "keyboard", accessibilityDescription: nil)?
        .withSymbolConfiguration(cfg) {
        let size = base.size
        let tinted = NSImage(size: size)
        tinted.lockFocus()
        base.draw(in: NSRect(origin: .zero, size: size))
        NSColor(srgbRed: 0.17, green: 0.17, blue: 0.19, alpha: 1).set()
        NSRect(origin: .zero, size: size).fill(using: .sourceIn)
        tinted.unlockFocus()
        tinted.draw(in: NSRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                               width: size.width, height: size.height))
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let sizes: [(Int, Int)] = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2),
                           (256, 1), (256, 2), (512, 1), (512, 2)]
for (n, scale) in sizes {
    let rep = render(pixels: n * scale)
    let name = "icon_\(n)x\(n)\(scale == 2 ? "@2x" : "").png"
    let data = rep.representation(using: .png, properties: [:])!
    try! data.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
}
