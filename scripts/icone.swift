import AppKit
import Foundation

let canvas: CGFloat = 1024
let body: CGFloat = 824
let margin = (canvas - body) / 2
let radius: CGFloat = 184.4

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
    ctx.setFillColor(CGColor(srgbRed: 10 / 255, green: 10 / 255, blue: 10 / 255, alpha: 1))
    ctx.fillPath()
    // A marca da referência, desenhada num ícone de 128 pt: três barras no sinal e o ponto de exclamação.
    let unit = body / 128 * factor
    let bar = 10 * unit
    let gap = 7 * unit
    let extra = 5 * unit
    let width = 3 * bar + 3 * gap + extra + bar
    var x = bodyRect.midX - width / 2
    ctx.setFillColor(CGColor(srgbRed: 205 / 255, green: 239 / 255, blue: 90 / 255, alpha: 1))
    for height in [30, 59, 39].map({ CGFloat($0) * unit }) {
        let rect = CGRect(x: x, y: bodyRect.midY - height / 2, width: bar, height: height)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: bar / 2, cornerHeight: bar / 2, transform: nil))
        ctx.fillPath()
        x += bar + gap
    }
    x += extra
    let stem = 42 * unit
    let point = 10 * unit
    let column = stem + gap + point
    let top = bodyRect.midY + column / 2
    ctx.setFillColor(CGColor(srgbRed: 245 / 255, green: 245 / 255, blue: 244 / 255, alpha: 1))
    for rect in [CGRect(x: x, y: top - stem, width: bar, height: stem),
                 CGRect(x: x, y: top - column, width: bar, height: point)] {
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: bar / 2, cornerHeight: bar / 2, transform: nil))
        ctx.fillPath()
    }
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
