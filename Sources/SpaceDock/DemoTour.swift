import AppKit
import SwiftUI

/// Guided tour of the demo mode (`--demo-tour [directory]`): the app drives itself with fake mouse
/// events, sent to its own window, that go through the same gestures as a real mouse.
/// With a directory, the tour is recorded: the window is captured at every step (frame-0000.png…),
/// then the app quits. This is what produces the README demo.
enum DemoTour {
    /// Fake cursor drawn during the tour: fake events do not move the real cursor.
    final class Pointer: ObservableObject {
        @Published var location: CGPoint?
        @Published var pressed = false
    }

    static let pointer = Pointer()
    /// Frame of the drawing area in the window, kept up to date by the view.
    static var canvasFrame = CGRect.zero

    /// Duration of one step of the tour, and of one frame of its recording.
    static let frameInterval = 0.03

    static func play(on model: DockModel, framesDirectory: URL?) {
        // Safety net: a stuck tour must not leave the app open forever.
        if framesDirectory != nil {
            DispatchQueue.global().asyncAfter(deadline: .now() + 120) { fail("the tour got stuck.", code: 2) }
        }
        Task { @MainActor in
            let tour = Tour(model: model, framesDirectory: framesDirectory)
            await tour.run()
            if framesDirectory != nil { NSApp.terminate(nil) }
        }
    }

    /// Ends a recording that cannot be trusted, so that it is not turned into a demo.
    private static func fail(_ message: String, code: Int32) -> Never {
        FileHandle.standardError.write(Data("SpaceDock demo tour: \(message)\n".utf8))
        exit(code)
    }

    @MainActor
    private final class Tour {
        /// The apps section once the tour is over: a recording that ends otherwise is rejected.
        /// Spacers go by their type, as their labels follow the system language.
        private static let expectedResult = [
            "Safari", "Messages", "Mail", "spacer-tile", "Photos", "Maps", "FaceTime", "spacer-tile", "Music", "small-spacer-tile",
        ]

        let model: DockModel
        let framesDirectory: URL?
        private var frame = 0
        private var clock: Timer?
        private var nextTick: CheckedContinuation<Void, Never>?
        private var resignObserver: NSObjectProtocol?
        private let writers = DispatchQueue(label: "DemoTour.frames", attributes: .concurrent)
        private let pendingWrites = DispatchGroup()

        init(model: DockModel, framesDirectory: URL?) {
            self.model = model
            self.framesDirectory = framesDirectory
        }

        func run() async {
            let recording = framesDirectory != nil
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if recording {
                // Fake clicks only land in an active window.
                guard await activate() else {
                    DemoTour.fail("the window could not be brought to the front.", code: 3)
                }
                resignObserver = NotificationCenter.default.addObserver(
                    forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
                ) { _ in
                    DemoTour.fail("the window lost focus during the tour.", code: 3)
                }
            }

            let size = DemoTour.canvasFrame.size
            let rest = CGPoint(x: size.width * 0.75, y: size.height * 0.8)
            pointer.location = rest
            let start = Date()
            startClock()
            await wait(0.8)

            await drag(from: tray(.spacer), to: between("Mail", "Maps"))
            await drag(from: tray(.spacer), to: between("FaceTime", "Music"))
            await drag(from: tray(.smallSpacer), to: between("Music", "System Settings"))
            await drag(from: center(of: "Photos"), to: center(of: "Maps", dx: -10))
            await drag(from: center(of: "System Settings"), to: above("FaceTime"), hold: 0.7)

            // Back where it started, so that the demo loops without a jump of the cursor.
            await glide(to: rest)
            await wait(1.5)
            clock?.invalidate()
            if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }

            guard recording else { return }
            let result = model.apps.map { $0.kind.tileType ?? $0.label }
            guard result == Self.expectedResult else {
                DemoTour.fail("unexpected result: \(result).", code: 4)
            }
            await withCheckedContinuation { written in
                pendingWrites.notify(queue: .main) { written.resume() }
            }
            // A recording much slower than the tour makes the animations look rushed once played back.
            print(String(
                format: "Recorded %d frames in %.1f s (%.1f s played back).",
                frame, Date().timeIntervalSince(start), Double(frame) * DemoTour.frameInterval
            ))
        }

        private func activate() async -> Bool {
            for _ in 0..<12 {
                if NSApp.isActive, window?.isKeyWindow == true { return true }
                NSApp.activate(ignoringOtherApps: true)
                window?.makeKeyAndOrderFront(nil)
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            return NSApp.isActive && window?.isKeyWindow == true
        }

        // MARK: Clock

        /// The tour advances one step per tick, and each tick captures the result of the step before:
        /// the recording stays regular whatever the capture costs.
        private func startClock() {
            let clock = Timer(timeInterval: DemoTour.frameInterval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.capture()
                    let waiting = self.nextTick
                    self.nextTick = nil
                    waiting?.resume()
                }
            }
            RunLoop.main.add(clock, forMode: .common)
            self.clock = clock
        }

        private func nextFrame() async {
            await withCheckedContinuation { nextTick = $0 }
        }

        private func wait(_ seconds: Double) async {
            for _ in 0..<max(1, Int((seconds / DemoTour.frameInterval).rounded())) {
                await nextFrame()
            }
        }

        // MARK: Landmarks, in the coordinate space of the drawing area

        private var layout: DockLayout {
            func slots(_ tiles: [DockTile]) -> [DockLayout.Slot] {
                tiles.map { DockLayout.Slot(id: $0.id, kind: $0.kind) }
            }
            return DockLayout(apps: slots(model.apps), others: slots(model.others), in: DemoTour.canvasFrame.size)
        }

        private func frame(of label: String) -> CGRect {
            let tile = (model.apps + model.others).first { $0.label == label }
            return tile.flatMap { layout.frames[$0.id] } ?? layout.bar
        }

        private func center(of label: String, dx: CGFloat = 0) -> CGPoint {
            let frame = frame(of: label)
            return CGPoint(x: frame.midX + dx, y: frame.midY)
        }

        /// Point between two neighboring items.
        private func between(_ left: String, _ right: String) -> CGPoint {
            let leftFrame = frame(of: left)
            return CGPoint(x: (leftFrame.maxX + frame(of: right).minX) / 2, y: leftFrame.midY)
        }

        private func above(_ label: String) -> CGPoint {
            let frame = frame(of: label)
            return CGPoint(x: frame.midX, y: frame.minY - 70)
        }

        private func tray(_ kind: TileKind) -> CGPoint {
            let cell = TrayLayout(in: DemoTour.canvasFrame.size).cells.first { $0.kind == kind }
            return CGPoint(x: cell?.frame.midX ?? 0, y: (cell?.frame.minY ?? 0) + 26)
        }

        // MARK: Gestures

        /// Drags from `start` to `end`, then stays there for `hold` seconds before releasing.
        private func drag(from start: CGPoint, to end: CGPoint, hold: Double = 0.4) async {
            await glide(to: start)
            await wait(0.2)
            pointer.pressed = true
            send(.leftMouseDown, at: start)
            await wait(0.2)
            await move(from: start, to: end, dragging: true) { self.send(.leftMouseDragged, at: $0) }
            await wait(hold)
            send(.leftMouseUp, at: end)
            pointer.pressed = false
            await wait(0.55)
        }

        private func glide(to end: CGPoint) async {
            await move(from: pointer.location ?? end, to: end, dragging: false) { pointer.location = $0 }
        }

        /// Moves along a slight arc, slowly at both ends, like a hand on a mouse.
        /// A longer way takes longer, and dragging is slower than moving the pointer alone.
        private func move(from start: CGPoint, to end: CGPoint, dragging: Bool, _ action: (CGPoint) -> Void) async {
            let dx = end.x - start.x, dy = end.y - start.y
            let distance = Double(hypot(dx, dy))
            let duration = dragging ? min(1.2, 0.5 + distance / 600) : min(0.8, 0.3 + distance / 1000)
            let steps = max(2, Int((duration / DemoTour.frameInterval).rounded()))
            let bend: CGFloat = 0.08
            let control = CGPoint(x: start.x + dx / 2 - dy * bend, y: start.y + dy / 2 + dx * bend)
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                let eased = t * t * t * (t * (6 * t - 15) + 10)
                let a = (1 - eased) * (1 - eased), b = 2 * (1 - eased) * eased, c = eased * eased
                action(CGPoint(
                    x: a * start.x + b * control.x + c * end.x,
                    y: a * start.y + b * control.y + c * end.y
                ))
                await nextFrame()
            }
        }

        private var window: NSWindow? {
            NSApp.windows.first(where: \.isVisible)
        }

        /// Sends a fake mouse event to the window, at the given point of the drawing area.
        private func send(_ type: NSEvent.EventType, at point: CGPoint) {
            pointer.location = point
            guard let window, let content = window.contentView else { return }
            // SwiftUI's "global" coordinate space: that of the content view, origin at the top left.
            let global = CGPoint(x: DemoTour.canvasFrame.minX + point.x, y: DemoTour.canvasFrame.minY + point.y)
            let local = content.isFlipped ? global : CGPoint(x: global.x, y: content.bounds.height - global.y)
            guard let event = NSEvent.mouseEvent(
                with: type, location: content.convert(local, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
            ) else { return }
            NSApp.postEvent(event, atStart: false)
        }

        // MARK: Captures

        /// A capture handed over to the encoding queue: the main thread no longer touches it.
        private struct Capture: @unchecked Sendable {
            let rep: NSBitmapImageRep
        }

        /// Captures the window from within the app, with no screen recording permission needed.
        private func capture() {
            guard let framesDirectory, let window, let view = window.contentView?.superview ?? window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            let url = framesDirectory.appendingPathComponent(String(format: "frame-%04d.png", frame))
            frame += 1
            // Encoding is slow: it is done off the main thread, so that it does not hold up the tour.
            let capture = Capture(rep: rep)
            writers.async(group: pendingWrites) {
                // sRGB, so that the colors do not depend on the display the tour was recorded on.
                let image = capture.rep.converting(to: .sRGB, renderingIntent: .default) ?? capture.rep
                try? image.representation(using: .png, properties: [:])?.write(to: url)
            }
        }
    }
}
