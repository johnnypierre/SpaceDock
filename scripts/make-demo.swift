// Rejoue la visite guidée du mode démo et écrit Assets/screenshot.png et Assets/demo.gif.
// À lancer depuis la racine du dépôt, après ./build-app.sh : swift scripts/make-demo.swift
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Image de la visite utilisée comme capture fixe : celle où un espace vient d'être ajouté et reste sélectionné.
let screenshotFrame = 6
let gifWidth = 900
let frameDelay = 0.9
let lastFrameDelay = 2.5

let fileManager = FileManager.default
let assets = URL(fileURLWithPath: "Assets", isDirectory: true)
let frames = fileManager.temporaryDirectory.appendingPathComponent("DockApp-demo-\(UUID().uuidString)", isDirectory: true)
try fileManager.createDirectory(at: frames, withIntermediateDirectories: true)
defer { try? fileManager.removeItem(at: frames) }

// L'app capture elle-même sa fenêtre à chaque étape, puis se ferme.
let app = Process()
app.executableURL = URL(fileURLWithPath: "DockApp.app/Contents/MacOS/DockApp")
app.arguments = ["--demo-tour", frames.path]
try app.run()
app.waitUntilExit()

let images = try fileManager.contentsOfDirectory(at: frames, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "png" }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }
guard images.count > screenshotFrame else {
    fatalError("La visite n'a produit que \(images.count) image(s).")
}

let screenshot = assets.appendingPathComponent("screenshot.png")
try? fileManager.removeItem(at: screenshot)
try fileManager.copyItem(at: images[screenshotFrame], to: screenshot)

let gifURL = assets.appendingPathComponent("demo.gif")
guard let gif = CGImageDestinationCreateWithURL(gifURL as CFURL, UTType.gif.identifier as CFString, images.count, nil) else {
    fatalError("Impossible de créer \(gifURL.path).")
}
CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
for (index, url) in images.enumerated() {
    let options = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: gifWidth,
    ] as CFDictionary
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
        fatalError("Image illisible : \(url.lastPathComponent)")
    }
    let delay = index == images.count - 1 ? lastFrameDelay : frameDelay
    CGImageDestinationAddImage(gif, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
}
guard CGImageDestinationFinalize(gif) else {
    fatalError("Impossible d'écrire \(gifURL.path).")
}
print("OK : Assets/screenshot.png, Assets/demo.gif (\(images.count) images)")
