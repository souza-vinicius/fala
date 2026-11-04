import AppKit
import Foundation

let canvas: CGFloat = 1024
let body: CGFloat = 824
let margin = (canvas - body) / 2
let radius: CGFloat = 184.4
let tile: CGFloat = 42
let scale = body / tile

func render(pixels: Int) -> NSBitmapImageRep {
    let side = CGFloat(pixels)
    let factor = side / canvas
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fputs("sem bitmap\n", stderr)
        exit(1)
    }
    rep.size = NSSize(width: side, height: side)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.clear(CGRect(x: 0, y: 0, width: side, height: side))
    let bodyRect = CGRect(x: margin * factor, y: margin * factor, width: body * factor, height: body * factor)
    ctx.addPath(CGPath(roundedRect: bodyRect, cornerWidth: radius * factor, cornerHeight: radius * factor, transform: nil))
    ctx.setFillColor(CGColor(red: 27 / 255, green: 24 / 255, blue: 21 / 255, alpha: 1))
    ctx.fillPath()
    let stroke = scale * factor
    let inner = bodyRect.insetBy(dx: stroke / 2, dy: stroke / 2)
    let innerRadius = max(0, radius * factor - stroke / 2)
    ctx.addPath(CGPath(roundedRect: inner, cornerWidth: innerRadius, cornerHeight: innerRadius, transform: nil))
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.12))
    ctx.setLineWidth(stroke)
    ctx.strokePath()
    let fontSize = 23 * scale * factor
    let base = NSFont.systemFont(ofSize: fontSize)
    let designed = base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor
    let face = NSFont(descriptor: designed, size: fontSize) ?? base
    let ink = NSColor(srgbRed: 246 / 255, green: 240 / 255, blue: 228 / 255, alpha: 1)
    let glyph = NSAttributedString(string: "f", attributes: [.font: face, .foregroundColor: ink])
    let box = CGRect(
        x: bodyRect.minX + 17.31 * scale * factor,
        y: bodyRect.maxY - (3.5 + 32) * scale * factor,
        width: 24 * scale * factor,
        height: 32 * scale * factor
    )
    glyph.draw(in: box)
    let dot = CGRect(
        x: bodyRect.minX + 30 * scale * factor,
        y: bodyRect.maxY - (35) * scale * factor,
        width: 5 * scale * factor,
        height: 5 * scale * factor
    )
    ctx.setFillColor(CGColor(srgbRed: 237 / 255, green: 106 / 255, blue: 67 / 255, alpha: 1))
    ctx.fillEllipse(in: dot)
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let saida = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/AppIcon.icns"
let pasta = (saida as NSString).deletingLastPathComponent
let conjunto = (pasta as NSString).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(atPath: conjunto)
try FileManager.default.createDirectory(atPath: conjunto, withIntermediateDirectories: true)
let nomes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]
for (pixels, nome) in nomes {
    let rep = render(pixels: pixels)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fputs("sem png\n", stderr)
        exit(1)
    }
    try png.write(to: URL(fileURLWithPath: (conjunto as NSString).appendingPathComponent(nome)))
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", conjunto, "-o", saida]
try iconutil.run()
iconutil.waitUntilExit()
if iconutil.terminationStatus != 0 {
    exit(iconutil.terminationStatus)
}
try? FileManager.default.removeItem(atPath: conjunto)
