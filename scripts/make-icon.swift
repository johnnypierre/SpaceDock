// Dessine l'icône de DockApp et écrit Assets/AppIcon.icns et Assets/icon.png.
// À lancer depuis la racine du dépôt : swift scripts/make-icon.swift
import AppKit

/// Dessine l'icône sur une grille de 1024 points, mise à l'échelle vers `size` pixels.
func drawIcon(in ctx: CGContext, size: CGFloat) {
    let scale = size / 1024
    ctx.scaleBy(x: scale, y: scale)
    let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

    func fillGradient(_ path: CGPath, from top: [CGFloat], to bottom: [CGFloat], diagonal: Bool = false) {
        let box = path.boundingBox
        let gradient = CGGradient(colorSpace: rgb, colorComponents: top + bottom, locations: [0, 1], count: 2)!
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: diagonal ? box.minX : box.midX, y: box.maxY),
            end: CGPoint(x: diagonal ? box.maxX : box.midX, y: box.minY),
            options: []
        )
        ctx.restoreGState()
    }

    // Corps : carré arrondi de 824 points centré, gabarit des icônes macOS.
    let body = CGPath(
        roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
        cornerWidth: 185, cornerHeight: 185, transform: nil
    )
    ctx.saveGState()
    // L'ombre n'est pas soumise à la transformation courante : on l'ajuste à la main.
    ctx.setShadow(offset: CGSize(width: 0, height: -12 * scale), blur: 24 * scale,
                  color: CGColor(gray: 0, alpha: 0.35))
    ctx.addPath(body)
    ctx.setFillColor(CGColor(colorSpace: rgb, components: [0.2, 0.25, 0.5, 1])!)
    ctx.fillPath()
    ctx.restoreGState()
    fillGradient(body, from: [0.20, 0.33, 0.72, 1], to: [0.56, 0.27, 0.62, 1], diagonal: true)

    // Barre du Dock : deux tuiles séparées par un espace vide.
    let tile: CGFloat = 190, gap: CGFloat = 22, padding: CGFloat = 30
    let barWidth = 3 * tile + 2 * gap + 2 * padding
    let barHeight = tile + 2 * padding
    let bar = CGRect(x: (1024 - barWidth) / 2, y: (1024 - barHeight) / 2, width: barWidth, height: barHeight)
    let barPath = CGPath(roundedRect: bar, cornerWidth: 64, cornerHeight: 64, transform: nil)
    ctx.addPath(barPath)
    ctx.setFillColor(CGColor(gray: 1, alpha: 0.22))
    ctx.fillPath()
    ctx.addPath(barPath)
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.4))
    ctx.setLineWidth(5)
    ctx.strokePath()

    for index in 0..<3 {
        let rect = CGRect(
            x: bar.minX + padding + CGFloat(index) * (tile + gap),
            y: bar.minY + padding, width: tile, height: tile
        )
        if index == 1 {
            // L'espace vide, en pointillés comme dans l'aperçu de l'app.
            let slot = CGPath(roundedRect: rect.insetBy(dx: 8, dy: 8), cornerWidth: 38, cornerHeight: 38, transform: nil)
            ctx.addPath(slot)
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.9))
            ctx.setLineWidth(12)
            ctx.setLineCap(.round)
            ctx.setLineDash(phase: 0, lengths: [30, 30])
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
        } else {
            let path = CGPath(roundedRect: rect, cornerWidth: 46, cornerHeight: 46, transform: nil)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -6 * scale), blur: 14 * scale,
                          color: CGColor(gray: 0, alpha: 0.25))
            ctx.addPath(path)
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fillPath()
            ctx.restoreGState()
            fillGradient(path, from: [1, 1, 1, 1], to: [0.86, 0.89, 0.97, 1])
        }
    }
}

func png(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    drawIcon(in: context.cgContext, size: CGFloat(pixels))
    context.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

let fileManager = FileManager.default
let assets = URL(fileURLWithPath: "Assets", isDirectory: true)
let iconset = fileManager.temporaryDirectory.appendingPathComponent("DockApp-\(UUID().uuidString).iconset")
try fileManager.createDirectory(at: assets, withIntermediateDirectories: true)
try fileManager.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? fileManager.removeItem(at: iconset) }

for points in [16, 32, 128, 256, 512] {
    try png(pixels: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try png(pixels: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
try png(pixels: 256).write(to: assets.appendingPathComponent("icon.png"))

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", assets.appendingPathComponent("AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    fatalError("iconutil a échoué (code \(iconutil.terminationStatus))")
}
print("OK : Assets/AppIcon.icns, Assets/icon.png")
