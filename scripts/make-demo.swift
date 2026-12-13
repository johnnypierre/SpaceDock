// Replays the guided tour of the demo mode and writes Assets/screenshot.png and Assets/demo.gif.
// Run from the repository root, after ./build-app.sh: swift scripts/make-demo.swift
// Do not touch the window during the tour: a real click interrupts the drag in progress.
// With a directory as argument, reuses the frames it contains instead of replaying the tour.
import Foundation
import ImageIO
import UniformTypeIdentifiers

let gifWidth = 900
/// Interval between two captures of the tour (see DemoTour.frameInterval).
let frameInterval = 0.1

let fileManager = FileManager.default
let assets = URL(fileURLWithPath: "Assets", isDirectory: true)
let frames: URL

if CommandLine.arguments.count > 1 {
    frames = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
} else {
    frames = fileManager.temporaryDirectory.appendingPathComponent("DockApp-demo-\(UUID().uuidString)", isDirectory: true)
    try fileManager.createDirectory(at: frames, withIntermediateDirectories: true)
    // The app drives itself, captures its own window, then quits.
    let app = Process()
    app.executableURL = URL(fileURLWithPath: "DockApp.app/Contents/MacOS/DockApp")
    app.arguments = ["--demo-tour", frames.path]
    try app.run()
    app.waitUntilExit()
}
defer {
    if CommandLine.arguments.count == 1 { try? fileManager.removeItem(at: frames) }
}

let images = try fileManager.contentsOfDirectory(at: frames, includingPropertiesForKeys: nil)
    .filter { $0.lastPathComponent.hasPrefix("frame-") }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }
let capture = frames.appendingPathComponent("screenshot.png")
guard !images.isEmpty, fileManager.fileExists(atPath: capture.path) else {
    fatalError("The tour did not produce its frames in \(frames.path).")
}

let screenshot = assets.appendingPathComponent("screenshot.png")
try? fileManager.removeItem(at: screenshot)
try fileManager.copyItem(at: capture, to: screenshot)

// Consecutive identical captures become a single frame, shown for longer.
var steps: [(url: URL, data: Data, delay: Double)] = []
for url in images {
    let data = try Data(contentsOf: url)
    if let last = steps.last, last.data == data {
        steps[steps.count - 1].delay += frameInterval
    } else {
        steps.append((url, data, frameInterval))
    }
}

let gifURL = assets.appendingPathComponent("demo.gif")
guard let gif = CGImageDestinationCreateWithURL(gifURL as CFURL, UTType.gif.identifier as CFString, steps.count, nil) else {
    fatalError("Couldn't create \(gifURL.path).")
}
CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
for step in steps {
    let options = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: gifWidth,
    ] as CFDictionary
    guard let source = CGImageSourceCreateWithData(step.data as CFData, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
        fatalError("Unreadable frame: \(step.url.lastPathComponent)")
    }
    CGImageDestinationAddImage(gif, image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: step.delay]] as CFDictionary)
}
guard CGImageDestinationFinalize(gif) else {
    fatalError("Couldn't write \(gifURL.path).")
}
print("OK: Assets/screenshot.png, Assets/demo.gif (\(steps.count) frames from \(images.count) captures)")
