// Replays the guided tour of the demo mode and writes Assets/demo.gif.
// Run from the repository root, after ./build-app.sh: swift scripts/make-demo.swift
// Needs ffmpeg (brew install ffmpeg) to encode the GIF.
// Do not use the Mac during the tour: the window has to stay in front, or the recording is rejected.
// With a directory as argument, encodes the frames it contains instead of replaying the tour.
import Foundation

/// Twice the width the README displays the demo at, to stay sharp on Retina displays.
let gifWidth = 1800
/// Frames per second of the recording (see DemoTour.frameInterval).
let frameRate = "100/3"

let fileManager = FileManager.default
let replay = CommandLine.arguments.count == 1
let frames = replay
    ? fileManager.temporaryDirectory.appendingPathComponent("SpaceDock-demo-\(UUID().uuidString)", isDirectory: true)
    : URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

/// Runs a program and waits for it, with the output going to this terminal.
func run(_ executable: String, _ arguments: [String]) throws -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    try process.run()
    process.waitUntilExit()
    return process.terminationStatus
}

if replay {
    try fileManager.createDirectory(at: frames, withIntermediateDirectories: true)
}
defer {
    if replay { try? fileManager.removeItem(at: frames) }
}

if replay {
    // The app drives itself, captures its own window, then quits. It checks the result of the tour:
    // a non-zero status means the recording is not worth encoding.
    // In English whatever the system language: the labels show in the recording, and the README is in English.
    let status = try run("SpaceDock.app/Contents/MacOS/SpaceDock", ["-AppleLanguages", "(en)", "--demo-tour", frames.path])
    guard status == 0 else {
        fatalError("The tour failed (status \(status)), Assets/demo.gif is left as it was.")
    }
}

// One palette for the whole demo, so that still areas do not flicker from one frame to the next,
// and only the rectangle that changed is encoded in each frame.
let filter = "[0:v]scale=\(gifWidth):-1:flags=lanczos,split[frames][sample];"
    + "[sample]palettegen=stats_mode=full[palette];"
    + "[frames][palette]paletteuse=dither=sierra2_4a:diff_mode=rectangle"
let status = try run("/usr/bin/env", [
    "ffmpeg", "-v", "error", "-y",
    "-framerate", frameRate, "-i", frames.appendingPathComponent("frame-%04d.png").path,
    "-filter_complex", filter, "-loop", "0", "Assets/demo.gif",
])
guard status == 0 else {
    fatalError("ffmpeg failed (status \(status)). Is it installed?")
}
print("OK: Assets/demo.gif")
