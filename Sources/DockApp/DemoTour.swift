import AppKit
import SwiftUI

/// Guided tour of the demo mode (`--demo-tour [directory]`): the app drives itself with fake mouse
/// events, sent to its own window, that go through the same gestures as a real mouse.
/// With a directory, the window is captured ten times a second (frame-000.png…), a still is taken
/// in the middle of a drag (screenshot.png), then the app quits: this is what produces the README images.
enum DemoTour {
    /// Fake cursor drawn during the tour: fake events do not move the real cursor.
    final class Pointer: ObservableObject {
        @Published var location: CGPoint?
    }

    static let pointer = Pointer()
    /// Frame of the drawing area in the window, kept up to date by the view.
    static var canvasFrame = CGRect.zero

    static let frameInterval = 0.1

    static func play(on model: DockModel, framesDirectory: URL?) {
        // Safety net: a stuck tour must not leave the app open forever.
        if framesDirectory != nil {
            DispatchQueue.global().asyncAfter(deadline: .now() + 90) { exit(2) }
        }
        Task { @MainActor in
            let tour = Tour(model: model, framesDirectory: framesDirectory)
            await tour.run()
            if framesDirectory != nil { NSApp.terminate(nil) }
        }
    }

    @MainActor
    private final class Tour {
        let model: DockModel
        let framesDirectory: URL?
        private var frame = 0
        private var timer: Timer?

        init(model: DockModel, framesDirectory: URL?) {
            self.model = model
            self.framesDirectory = framesDirectory
        }

        func run() async {
            await pause(1.5)
            let size = DemoTour.canvasFrame.size
            pointer.location = CGPoint(x: size.width * 0.75, y: size.height * 0.8)
            startCapturing()
            await pause(0.6)

            await drag(from: tray(.spacer), to: between("Mail", "Maps"))
            await drag(from: tray(.spacer), to: between("FaceTime", "Music"), snapshotMidway: true)
            await drag(from: tray(.smallSpacer), to: between("Music", "System Settings"))
            await drag(from: center(of: "Photos"), to: center(of: "Maps", dx: -10))
            await drag(from: center(of: "System Settings"), to: above("FaceTime"))

            await glide(to: CGPoint(x: size.width * 0.75, y: size.height * 0.8))
            await pause(1.2)
            timer?.invalidate()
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

        private func drag(from start: CGPoint, to end: CGPoint, snapshotMidway: Bool = false) async {
            await glide(to: start)
            await pause(0.25)
            send(.leftMouseDown, at: start)
            await move(from: start, to: end, steps: 16) { self.send(.leftMouseDragged, at: $0) }
            await pause(0.35)
            if snapshotMidway, let framesDirectory {
                snapshot(to: framesDirectory.appendingPathComponent("screenshot.png"))
            }
            await pause(0.25)
            send(.leftMouseUp, at: end)
            await pause(0.6)
        }

        private func glide(to end: CGPoint) async {
            await move(from: pointer.location ?? end, to: end, steps: 10) { pointer.location = $0 }
        }

        private func move(from start: CGPoint, to end: CGPoint, steps: Int, _ action: (CGPoint) -> Void) async {
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                let eased = t * t * (3 - 2 * t)
                action(CGPoint(x: start.x + (end.x - start.x) * eased, y: start.y + (end.y - start.y) * eased))
                await pause(0.035)
            }
        }

        private func pause(_ seconds: Double) async {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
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

        private func startCapturing() {
            guard let framesDirectory else { return }
            let timer = Timer(timeInterval: DemoTour.frameInterval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.snapshot(to: framesDirectory.appendingPathComponent(String(format: "frame-%03d.png", self.frame)))
                    self.frame += 1
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }

        /// Captures the window from within the app, with no screen recording permission needed.
        private func snapshot(to url: URL) {
            guard let window, let view = window.contentView?.superview ?? window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
        }
    }
}
